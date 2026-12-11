import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../config/hardware_config.dart';

/// High-level BLE lifecycle states exposed to the UI.
enum BleConnectionStatus {
  disconnected,
  scanning,
  connecting,
  connected,
}

/// Parsed obstacle notification emitted on the wearable's TX characteristic.
///
/// Firmware format: `OBSTACLE:<distance> cm` (e.g. `OBSTACLE:45 cm`).
class ObstacleAlert {
  final int distanceCm;
  final String rawPayload;
  final DateTime receivedAt;

  const ObstacleAlert({
    required this.distanceCm,
    required this.rawPayload,
    required this.receivedAt,
  });

  /// Parses an incoming TX string. Returns `null` if it is not a valid obstacle alert.
  static ObstacleAlert? tryParse(String payload) {
    final trimmed = payload.trim();
    if (!trimmed.toUpperCase().startsWith(NaviaBleProtocol.obstaclePrefix)) {
      return null;
    }

    final remainder = trimmed.substring(NaviaBleProtocol.obstaclePrefix.length).trim();
    final match = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(remainder);
    if (match == null) return null;

    final parsed = double.tryParse(match.group(1)!);
    if (parsed == null) return null;

    return ObstacleAlert(
      distanceCm: parsed.round(),
      rawPayload: trimmed,
      receivedAt: DateTime.now(),
    );
  }
}

/// Outcome of attempting to write a command byte to the wearable RX characteristic.
enum CommandSendResult {
  sent,
  suppressedBySafety,
  notConnected,
  failed,
}

/// Two-way BLE GATT client for the NAVIA ESP32-WROOM-32 wearable.
///
/// Manages runtime permissions, device discovery, connection lifecycle,
/// automatic background reconnection, non-blocking RX writes, and TX
/// ultrasonic obstacle notifications with safety-override synchronization.
class BleService {
  static final BleService _instance = BleService._internal();
  factory BleService() => _instance;
  BleService._internal();

  static final Guid _serviceUuid = Guid(NaviaBleProtocol.serviceUuid);
  static final Guid _rxCharUuid = Guid(NaviaBleProtocol.rxCharacteristicUuid);
  static final Guid _txCharUuid = Guid(NaviaBleProtocol.txCharacteristicUuid);

  BluetoothDevice? _connectedDevice;
  BluetoothDevice? _lastKnownDevice;
  BluetoothCharacteristic? _rxCharacteristic;
  BluetoothCharacteristic? _txCharacteristic;

  StreamSubscription<List<ScanResult>>? _scanSubscription;
  StreamSubscription<bool>? _isScanningSubscription;
  StreamSubscription<BluetoothConnectionState>? _connectionSubscription;
  StreamSubscription<List<int>>? _notifySubscription;
  StreamSubscription<BluetoothAdapterState>? _adapterStateSubscription;

  Timer? _hazardAutoClearTimer;
  Timer? _reconnectTimer;
  bool _autoReconnectEnabled = false;
  bool _isConnecting = false;
  bool _isReconnecting = false;

  // Reactive state notifiers for UI layers
  final ValueNotifier<BleConnectionStatus> statusNotifier =
      ValueNotifier<BleConnectionStatus>(BleConnectionStatus.disconnected);
  final ValueNotifier<bool> isConnectedNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> isScanningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> autoReconnectNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String?> connectedDeviceNameNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<String?> statusMessageNotifier = ValueNotifier<String?>(null);
  final ValueNotifier<List<ScanResult>> discoveredDevicesNotifier =
      ValueNotifier<List<ScanResult>>([]);

  // Telemetry & safety override state
  final ValueNotifier<WearableCommand?> lastCommandSentNotifier =
      ValueNotifier<WearableCommand?>(null);
  final ValueNotifier<String> lastCommandTelemetryNotifier = ValueNotifier<String>('-');
  final ValueNotifier<ObstacleAlert?> activeObstacleAlertNotifier =
      ValueNotifier<ObstacleAlert?>(null);
  final ValueNotifier<ObstacleAlert?> lastObstacleAlertNotifier =
      ValueNotifier<ObstacleAlert?>(null);

  final List<ScanResult> _discoveredDevices = [];
  final StreamController<ObstacleAlert> _obstacleController =
      StreamController<ObstacleAlert>.broadcast();

  /// Fires whenever a fresh `OBSTACLE:<distance> cm` notification arrives on TX.
  Stream<ObstacleAlert> get onObstacleAlert => _obstacleController.stream;

  bool get isConnected => isConnectedNotifier.value;
  bool get isHazardOverrideActive => activeObstacleAlertNotifier.value != null;
  BluetoothDevice? get connectedDevice => _connectedDevice;
  List<ScanResult> get discoveredDevices => List.unmodifiable(_discoveredDevices);

  /// Requests Android Bluetooth & Location permissions required for BLE scanning.
  Future<bool> ensurePermissions() async {
    try {
      final statuses = await [
        Permission.bluetoothScan,
        Permission.bluetoothConnect,
        Permission.locationWhenInUse,
      ].request();

      final scanGranted = statuses[Permission.bluetoothScan]?.isGranted ?? false;
      final connectGranted = statuses[Permission.bluetoothConnect]?.isGranted ?? false;
      final locationGranted = statuses[Permission.locationWhenInUse]?.isGranted ?? false;

      // Android 12+ requires bluetoothScan & bluetoothConnect; older Android uses location.
      final allowed = (scanGranted && connectGranted) || locationGranted;
      if (!allowed) {
        statusMessageNotifier.value = 'Bluetooth permissions denied';
        debugPrint('[BLE] Required Bluetooth permissions not granted');
      }
      return allowed;
    } catch (e) {
      debugPrint('[BLE] Permission check error: $e');
      return false;
    }
  }

  /// Checks whether permissions are already granted without prompting the user.
  Future<bool> _hasPermissionsSilently() async {
    try {
      final scan = await Permission.bluetoothScan.isGranted;
      final connect = await Permission.bluetoothConnect.isGranted;
      final location = await Permission.locationWhenInUse.isGranted;
      return (scan && connect) || location;
    } catch (_) {
      return false;
    }
  }

  /// Ensures Bluetooth adapter is powered on (requests enable on Android when needed).
  Future<bool> _ensureAdapterOn({bool promptTurnOn = true}) async {
    try {
      final state = await FlutterBluePlus.adapterState.first.timeout(
        const Duration(seconds: 3),
        onTimeout: () => FlutterBluePlus.adapterStateNow,
      );
      if (state == BluetoothAdapterState.on) {
        return true;
      }
      if (promptTurnOn) {
        debugPrint('[BLE] Bluetooth adapter is off. Requesting turn on...');
        await FlutterBluePlus.turnOn();
        final nextState = await FlutterBluePlus.adapterState
            .where((s) => s == BluetoothAdapterState.on)
            .first
            .timeout(const Duration(seconds: 5), onTimeout: () => BluetoothAdapterState.off);
        return nextState == BluetoothAdapterState.on;
      }
      return false;
    } catch (e) {
      debugPrint('[BLE] Adapter check error: $e');
      return false;
    }
  }

  /// Watches Bluetooth adapter state to gracefully clear state when BT turns off
  /// and resume reconnection when BT comes back on.
  void _ensureAdapterWatcher() {
    _adapterStateSubscription ??= FlutterBluePlus.adapterState.listen((state) {
      if (state != BluetoothAdapterState.on) {
        _handleUnexpectedDisconnect(reason: 'Bluetooth adapter turned off');
      } else if (_autoReconnectEnabled && !isConnected && !_isConnecting) {
        unawaited(_attemptReconnectTick());
      }
    });
  }

  /// One-tap Scan & Connect entry point for the UI.
  ///
  /// Enables background auto-reconnect, checks existing system connections first,
  /// and scans for `NAVIA-Wearable` if not already connected.
  Future<void> scanAndConnect() async {
    _setAutoReconnect(true);
    _ensureAdapterWatcher();

    // Check if the OS already holds an active connection to NAVIA-Wearable
    for (final dev in FlutterBluePlus.connectedDevices) {
      if (_isTargetDevice(dev.platformName, dev.advName, const [])) {
        await connectToDevice(dev);
        return;
      }
    }

    await startScan(autoConnectTarget: true);
  }

  /// Starts a real BLE scan for nearby peripherals, auto-connecting to `NAVIA-Wearable`
  /// when [autoConnectTarget] is true.
  Future<void> startScan({
    Duration timeout = BleTimingConfig.scanTimeout,
    bool autoConnectTarget = true,
    bool silentPermissions = false,
  }) async {
    _ensureAdapterWatcher();

    final hasPerms = silentPermissions
        ? await _hasPermissionsSilently()
        : await ensurePermissions();
    if (!hasPerms) {
      isScanningNotifier.value = false;
      if (!isConnected) {
        statusNotifier.value = BleConnectionStatus.disconnected;
      }
      return;
    }

    final btOn = await _ensureAdapterOn(promptTurnOn: !silentPermissions);
    if (!btOn) {
      statusMessageNotifier.value = 'Turn on Bluetooth to connect';
      isScanningNotifier.value = false;
      if (!isConnected) {
        statusNotifier.value = BleConnectionStatus.disconnected;
      }
      return;
    }

    _discoveredDevices.clear();
    discoveredDevicesNotifier.value = [];
    if (!isConnected) {
      statusNotifier.value = BleConnectionStatus.scanning;
      statusMessageNotifier.value = 'Scanning for ${NaviaBleProtocol.deviceName}...';
    }

    try {
      await _isScanningSubscription?.cancel();
      _isScanningSubscription = FlutterBluePlus.isScanning.listen((scanning) {
        isScanningNotifier.value = scanning;
        if (!scanning && !isConnected && !_isConnecting) {
          statusNotifier.value = BleConnectionStatus.disconnected;
          if (_autoReconnectEnabled) {
            statusMessageNotifier.value = 'Waiting for ${NaviaBleProtocol.deviceName}...';
          }
        }
      });

      await _scanSubscription?.cancel();
      _scanSubscription = FlutterBluePlus.scanResults.listen((results) {
        for (final r in results) {
          final index = _discoveredDevices.indexWhere(
            (d) => d.device.remoteId == r.device.remoteId,
          );
          if (index != -1) {
            _discoveredDevices[index] = r;
          } else {
            _discoveredDevices.add(r);
          }

          if (autoConnectTarget &&
              !isConnected &&
              !_isConnecting &&
              _isTargetDevice(
                r.device.platformName,
                r.advertisementData.advName,
                r.advertisementData.serviceUuids,
              )) {
            debugPrint(
              '[BLE] Found ${NaviaBleProtocol.deviceName} (${r.device.remoteId}), connecting...',
            );
            unawaited(connectToDevice(r.device));
          }
        }
        discoveredDevicesNotifier.value = List<ScanResult>.from(_discoveredDevices);
      });

      await FlutterBluePlus.startScan(timeout: timeout);
    } catch (e) {
      debugPrint('[BLE] Scan exception: $e');
      isScanningNotifier.value = false;
      if (!isConnected && !_isConnecting) {
        statusNotifier.value = BleConnectionStatus.disconnected;
        statusMessageNotifier.value = 'Scan failed — tap Scan & Connect';
      }
    }
  }

  /// Stops an active BLE scan safely.
  Future<void> stopScan() async {
    try {
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan();
      }
      await _scanSubscription?.cancel();
      _scanSubscription = null;
      isScanningNotifier.value = false;
    } catch (e) {
      debugPrint('[BLE] Stop scan exception: $e');
    }
  }

  /// Connects to [device], discovers the NAVIA GATT service, and subscribes to TX notifications.
  Future<bool> connectToDevice(BluetoothDevice device) async {
    if (_isConnecting) return false;
    _isConnecting = true;
    _setAutoReconnect(true);
    _ensureAdapterWatcher();

    try {
      await stopScan();

      final displayName = _resolveDeviceName(device);
      statusNotifier.value = BleConnectionStatus.connecting;
      statusMessageNotifier.value = 'Connecting to $displayName...';
      debugPrint('[BLE] Connecting to $displayName (${device.remoteId})...');

      await device.connect(
        autoConnect: false,
        timeout: BleTimingConfig.connectTimeout,
      );

      _connectedDevice = device;
      _lastKnownDevice = device;

      await _connectionSubscription?.cancel();
      _connectionSubscription = device.connectionState.listen(
        (state) {
          if (state == BluetoothConnectionState.disconnected) {
            _handleUnexpectedDisconnect(reason: 'Link lost');
          }
        },
        onError: (Object err) {
          debugPrint('[BLE] Connection state stream error: $err');
          _handleUnexpectedDisconnect(reason: 'Connection error');
        },
      );

      // Discover NAVIA GATT service and RX/TX characteristics
      final services = await device.discoverServices();
      BluetoothCharacteristic? foundRx;
      BluetoothCharacteristic? foundTx;

      for (final service in services) {
        if (service.uuid == _serviceUuid) {
          for (final char in service.characteristics) {
            if (char.uuid == _rxCharUuid) {
              foundRx = char;
            } else if (char.uuid == _txCharUuid) {
              foundTx = char;
            }
          }
        }
      }

      if (foundRx == null || foundTx == null) {
        debugPrint('[BLE] Required NAVIA GATT characteristics not found on $displayName');
        statusMessageNotifier.value = 'NAVIA service not found on device';
        await _cleanupConnection(disconnectDevice: true);
        return false;
      }

      _rxCharacteristic = foundRx;
      _txCharacteristic = foundTx;
      await _subscribeToObstacleNotifications(foundTx);

      isConnectedNotifier.value = true;
      connectedDeviceNameNotifier.value = displayName;
      statusNotifier.value = BleConnectionStatus.connected;
      statusMessageNotifier.value = 'Connected to $displayName';
      _stopReconnectLoop();

      debugPrint('[BLE] Connected to $displayName (RX & TX ready)');
      return true;
    } catch (e) {
      debugPrint('[BLE] Connection failed: $e');
      await _cleanupConnection(disconnectDevice: false);
      statusMessageNotifier.value = 'Connection failed — retrying...';
      _scheduleReconnectLoop();
      return false;
    } finally {
      _isConnecting = false;
    }
  }

  /// Subscribes to the TX characteristic (`beb5483f-...`) for `OBSTACLE:<distance> cm` alerts.
  Future<void> _subscribeToObstacleNotifications(BluetoothCharacteristic char) async {
    try {
      await _notifySubscription?.cancel();
      await char.setNotifyValue(true);

      _notifySubscription = char.onValueReceived.listen(
        (data) {
          if (data.isEmpty) return;
          final payload = utf8.decode(data, allowMalformed: true).trim();
          debugPrint('[BLE TX] Notification received: "$payload"');

          final alert = ObstacleAlert.tryParse(payload);
          if (alert != null) {
            _handleObstacleAlert(alert);
          }
        },
        onError: (Object err) {
          debugPrint('[BLE TX] Notification stream error: $err');
        },
      );
    } catch (e) {
      debugPrint('[BLE] Failed to enable TX notifications: $e');
      rethrow;
    }
  }

  /// Synchronizes app safety override with the firmware's `< 80 cm` ultrasonic override.
  ///
  /// Auto-clears after [SafetyConfig.hazardAutoClear] (1.5 s) if no further notification arrives.
  void _handleObstacleAlert(ObstacleAlert alert) {
    activeObstacleAlertNotifier.value = alert;
    lastObstacleAlertNotifier.value = alert;
    if (!_obstacleController.isClosed) {
      _obstacleController.add(alert);
    }

    _hazardAutoClearTimer?.cancel();
    _hazardAutoClearTimer = Timer(SafetyConfig.hazardAutoClear, () {
      activeObstacleAlertNotifier.value = null;
      debugPrint('[BLE SAFETY] Obstacle alert auto-cleared after 1.5s');
    });
  }

  /// Writes a single ASCII command byte (`L`, `R`, `A`, `S`, `F`) to the RX characteristic.
  ///
  /// Non-blocking when the characteristic supports `writeWithoutResponse` (`WriteNR`).
  /// Automatically suppresses navigation cues (`L`, `R`, `A`, `F`) while a live obstacle
  /// safety override is active unless [bypassSafetyOverride] is true.
  Future<CommandSendResult> sendNavCommand(
    WearableCommand command, {
    bool bypassSafetyOverride = false,
  }) async {
    if (!bypassSafetyOverride &&
        command.isNavigationCue &&
        isHazardOverrideActive) {
      debugPrint(
        '[BLE SAFETY] Suppressed nav command "${command.code}" while obstacle override is active',
      );
      lastCommandTelemetryNotifier.value =
          '${command.code} (paused — obstacle < ${SafetyConfig.obstacleThresholdCm.toInt()} cm)';
      return CommandSendResult.suppressedBySafety;
    }

    final rx = _rxCharacteristic;
    if (rx == null || !isConnected) {
      debugPrint('[BLE] Cannot send "${command.code}": wearable not connected');
      return CommandSendResult.notConnected;
    }

    try {
      final bytes = utf8.encode(command.code);
      final useWithoutResponse = rx.properties.writeWithoutResponse;
      await rx.write(bytes, withoutResponse: useWithoutResponse);

      lastCommandSentNotifier.value = command;
      lastCommandTelemetryNotifier.value = '${command.code} · ${command.shortLabel}';
      debugPrint(
        '[BLE RX] Sent "${command.code}" (${command.shortLabel}, withoutResponse=$useWithoutResponse)',
      );
      return CommandSendResult.sent;
    } catch (e) {
      debugPrint('[BLE RX] Write failed for "${command.code}": $e');
      // If write failed due to dropped link, handle disconnect cleanly without crashing
      if (_connectedDevice?.isDisconnected ?? true) {
        _handleUnexpectedDisconnect(reason: 'Write failed (disconnected)');
      }
      return CommandSendResult.failed;
    }
  }

  /// Convenience wrapper accepting a raw single-letter ASCII code (`L`, `R`, `A`, `S`, `F`).
  Future<CommandSendResult> sendRawCode(
    String code, {
    bool bypassSafetyOverride = false,
  }) async {
    final cmd = WearableCommand.fromCode(code);
    if (cmd == null) {
      debugPrint('[BLE] Ignored unknown command code: "$code"');
      return CommandSendResult.failed;
    }
    return sendNavCommand(cmd, bypassSafetyOverride: bypassSafetyOverride);
  }

  /// Starts passive background reconnection when permissions are already granted.
  ///
  /// Call during app startup so the app silently reconnects as soon as the wearable
  /// powers on or comes back in range.
  Future<void> startBackgroundAutoReconnect() async {
    _setAutoReconnect(true);
    _ensureAdapterWatcher();
    if (isConnected || _isConnecting) return;

    final hasPerms = await _hasPermissionsSilently();
    if (!hasPerms) {
      statusMessageNotifier.value = 'Tap Scan & Connect to pair wearable';
      return;
    }

    _scheduleReconnectLoop();
    unawaited(_attemptReconnectTick());
  }

  /// Disconnects from the current wearable.
  ///
  /// When [userInitiated] is true, background auto-reconnect is also disabled until
  /// the user taps `Scan & Connect` again.
  Future<void> disconnect({bool userInitiated = true}) async {
    if (userInitiated) {
      _setAutoReconnect(false);
      _stopReconnectLoop();
    }
    await stopScan();
    await _cleanupConnection(disconnectDevice: true);
    statusMessageNotifier.value = 'Disconnected';
  }

  void _handleUnexpectedDisconnect({required String reason}) {
    final wasConnected = isConnected || _connectedDevice != null;
    if (!wasConnected && statusNotifier.value == BleConnectionStatus.disconnected) {
      return;
    }

    debugPrint('[BLE] Unexpected disconnect ($reason)');
    unawaited(_cleanupConnection(disconnectDevice: false));

    if (_autoReconnectEnabled) {
      statusMessageNotifier.value = 'Disconnected — auto-reconnecting...';
      _scheduleReconnectLoop();
    } else {
      statusMessageNotifier.value = 'Disconnected';
    }
  }

  Future<void> _cleanupConnection({required bool disconnectDevice}) async {
    _hazardAutoClearTimer?.cancel();
    _hazardAutoClearTimer = null;
    activeObstacleAlertNotifier.value = null;

    final deviceToDisconnect = _connectedDevice;
    _connectedDevice = null;
    _rxCharacteristic = null;
    _txCharacteristic = null;

    try {
      await _notifySubscription?.cancel();
    } catch (_) {}
    _notifySubscription = null;

    try {
      await _connectionSubscription?.cancel();
    } catch (_) {}
    _connectionSubscription = null;

    if (disconnectDevice && deviceToDisconnect != null) {
      try {
        await deviceToDisconnect.disconnect();
      } catch (e) {
        debugPrint('[BLE] Disconnect cleanup note: $e');
      }
    }

    isConnectedNotifier.value = false;
    connectedDeviceNameNotifier.value = null;
    if (!isScanningNotifier.value && !_isConnecting) {
      statusNotifier.value = BleConnectionStatus.disconnected;
    }
  }

  void _setAutoReconnect(bool enabled) {
    _autoReconnectEnabled = enabled;
    autoReconnectNotifier.value = enabled;
  }

  void _scheduleReconnectLoop() {
    if (!_autoReconnectEnabled) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(BleTimingConfig.reconnectInterval, (_) {
      unawaited(_attemptReconnectTick());
    });
  }

  void _stopReconnectLoop() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> _attemptReconnectTick() async {
    if (!_autoReconnectEnabled || isConnected || _isConnecting || _isReconnecting) {
      return;
    }
    _isReconnecting = true;

    try {
      final hasPerms = await _hasPermissionsSilently();
      if (!hasPerms) return;

      final btOn = await _ensureAdapterOn(promptTurnOn: false);
      if (!btOn) return;

      // Try fast direct reconnect to the last paired NAVIA-Wearable first
      final known = _lastKnownDevice;
      if (known != null) {
        debugPrint('[BLE] Auto-reconnect: trying direct connect to ${known.remoteId}...');
        final ok = await connectToDevice(known);
        if (ok) return;
      }

      // Otherwise run a short quiet scan to find NAVIA-Wearable when it powers on
      if (!FlutterBluePlus.isScanningNow) {
        await startScan(
          timeout: const Duration(seconds: 4),
          autoConnectTarget: true,
          silentPermissions: true,
        );
      }
    } catch (e) {
      debugPrint('[BLE] Auto-reconnect tick error: $e');
    } finally {
      _isReconnecting = false;
    }
  }

  bool _isTargetDevice(String platformName, String advName, List<Guid> serviceUuids) {
    return platformName == NaviaBleProtocol.deviceName ||
        advName == NaviaBleProtocol.deviceName ||
        serviceUuids.contains(_serviceUuid);
  }

  String _resolveDeviceName(BluetoothDevice device) {
    if (device.platformName.isNotEmpty) return device.platformName;
    if (device.advName.isNotEmpty) return device.advName;
    return NaviaBleProtocol.deviceName;
  }

  void dispose() {
    _stopReconnectLoop();
    _hazardAutoClearTimer?.cancel();
    _adapterStateSubscription?.cancel();
    _isScanningSubscription?.cancel();
    _scanSubscription?.cancel();
    unawaited(disconnect(userInitiated: true));
    _obstacleController.close();
  }
}
