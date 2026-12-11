import 'package:flutter/material.dart';

import '../config/hardware_config.dart';
import '../services/ble/ble_service.dart';

/// Screen managing BLE pairing, single-motor haptic verification, and hardware diagnostics
/// for the finalized ESP32-WROOM-32 wearable (`NAVIA-Wearable`).
class BleSetupScreen extends StatefulWidget {
  const BleSetupScreen({super.key});

  @override
  State<BleSetupScreen> createState() => _BleSetupScreenState();
}

class _BleSetupScreenState extends State<BleSetupScreen> {
  final BleService _ble = BleService();

  @override
  void initState() {
    super.initState();
    if (!_ble.isConnected) {
      _ble.scanAndConnect();
    }
  }

  Future<void> _sendDiagnosticCommand(WearableCommand command) async {
    final result = await _ble.sendNavCommand(
      command,
      bypassSafetyOverride: command == WearableCommand.stop,
    );
    if (!mounted) return;

    if (result == CommandSendResult.notConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Connect to NAVIA-Wearable first to test motor & LED.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
    } else if (result == CommandSendResult.suppressedBySafety) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Paused: obstacle detected within 80 cm.'),
          backgroundColor: Color(0xFFD97706),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F172A),
      appBar: AppBar(
        title: const Text('Wearable Hardware & BLE'),
        backgroundColor: const Color(0xFF1E293B),
        elevation: 0,
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: _ble.isScanningNotifier,
            builder: (context, scanning, _) {
              return IconButton(
                icon: Icon(
                  scanning ? Icons.stop_circle_outlined : Icons.refresh_rounded,
                ),
                onPressed: () {
                  if (scanning) {
                    _ble.stopScan();
                  } else {
                    _ble.scanAndConnect();
                  }
                },
                tooltip: scanning ? 'Stop Scan' : 'Scan & Connect',
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16.0),
          children: [
            // Connection Status Card
            AnimatedBuilder(
              animation: Listenable.merge([
                _ble.statusNotifier,
                _ble.connectedDeviceNameNotifier,
                _ble.statusMessageNotifier,
              ]),
              builder: (context, _) {
                final status = _ble.statusNotifier.value;
                final isConnected = status == BleConnectionStatus.connected;
                final isBusy = status == BleConnectionStatus.scanning ||
                    status == BleConnectionStatus.connecting;
                final devName =
                    _ble.connectedDeviceNameNotifier.value ?? NaviaBleProtocol.deviceName;
                final subtitle = _ble.statusMessageNotifier.value ??
                    (isConnected
                        ? 'ESP32-WROOM-32 · D18 Haptic+LED · D19/D21 HC-SR04'
                        : 'Tap Scan & Connect to pair ${NaviaBleProtocol.deviceName}');

                return Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: isConnected
                        ? const Color(0xFF064E3B)
                        : const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: isConnected
                          ? const Color(0xFF10B981)
                          : isBusy
                              ? const Color(0xFF38BDF8)
                              : const Color(0xFF334155),
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isConnected
                                ? Icons.bluetooth_connected
                                : isBusy
                                    ? Icons.bluetooth_searching
                                    : Icons.bluetooth_disabled,
                            color: isConnected
                                ? const Color(0xFF34D399)
                                : isBusy
                                    ? const Color(0xFF38BDF8)
                                    : const Color(0xFFF87171),
                            size: 32,
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isConnected ? 'Connected to $devName' : 'Disconnected',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  subtitle,
                                  style: TextStyle(
                                    color: isConnected
                                        ? const Color(0xFFA7F3D0)
                                        : const Color(0xFF94A3B8),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: isConnected
                            ? ElevatedButton.icon(
                                onPressed: () => _ble.disconnect(userInitiated: true),
                                icon: const Icon(Icons.link_off_rounded),
                                label: const Text(
                                  'Disconnect',
                                  style: TextStyle(fontWeight: FontWeight.w800),
                                ),
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  backgroundColor: const Color(0xFFDC2626),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              )
                            : ElevatedButton.icon(
                                onPressed: isBusy ? null : () => _ble.scanAndConnect(),
                                icon: Icon(
                                  isBusy
                                      ? Icons.hourglass_top_rounded
                                      : Icons.bluetooth_searching_rounded,
                                ),
                                label: Text(
                                  isBusy ? 'Scanning / Connecting...' : 'Scan & Connect',
                                  style: const TextStyle(fontWeight: FontWeight.w800),
                                ),
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 48),
                                  backgroundColor: const Color(0xFF0284C7),
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 20),

            // Single-Motor & Parallel Red LED Pattern Verification
            const Text(
              'TEST SINGLE MOTOR & RED LED (GPIO 18)',
              style: TextStyle(
                color: Color(0xFF94A3B8),
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            AnimatedBuilder(
              animation: Listenable.merge([
                _ble.lastCommandTelemetryNotifier,
                _ble.activeObstacleAlertNotifier,
                _ble.lastObstacleAlertNotifier,
              ]),
              builder: (context, _) {
                final activeAlert = _ble.activeObstacleAlertNotifier.value;
                final lastAlert = _ble.lastObstacleAlertNotifier.value;
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: activeAlert != null
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF334155),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Last Sent: ${_ble.lastCommandTelemetryNotifier.value}',
                        style: const TextStyle(
                          color: Color(0xFF38BDF8),
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Last TX Alert: ${lastAlert?.rawPayload ?? 'None'}'
                        '${activeAlert != null ? '  (SAFETY OVERRIDE ACTIVE)' : ''}',
                        style: TextStyle(
                          color: activeAlert != null
                              ? const Color(0xFFF87171)
                              : const Color(0xFFCBD5E1),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _sendDiagnosticCommand(WearableCommand.left),
                    icon: const Icon(Icons.turn_left_rounded),
                    label: const Text('Left (L)\n1×250 ms'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: const Color(0xFF0284C7),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _sendDiagnosticCommand(WearableCommand.right),
                    icon: const Icon(Icons.turn_right_rounded),
                    label: const Text('Right (R)\n2×200 ms'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: const Color(0xFF4F46E5),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _sendDiagnosticCommand(WearableCommand.arrived),
                    icon: const Icon(Icons.flag_rounded),
                    label: const Text('Arrived (A)\n700 ms'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _sendDiagnosticCommand(WearableCommand.forward),
                    icon: const Icon(Icons.straight_rounded),
                    label: const Text('Forward (F)\nLog only'),
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                      backgroundColor: const Color(0xFF334155),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => _sendDiagnosticCommand(WearableCommand.stop),
                icon: const Icon(Icons.warning_amber_rounded),
                label: const Text('Hazard Stop (S) — 4×90 ms Rapid Warning'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: const Color(0xFFDC2626),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Finalized Hardware Profile Card
            const Text(
              'FINALIZED HARDWARE PROFILE',
              style: TextStyle(
                color: Color(0xFF94A3B8),
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF1E293B),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    HardwareProfile.microcontroller,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Power: ${HardwareProfile.power}',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
                  const Text(
                    'Boot: ${HardwareProfile.bootBehavior}',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                  ),
                  const Divider(color: Color(0xFF334155), height: 18),
                  ...HardwareProfile.pins.map(
                    (pin) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 72,
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF0F172A),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: const Color(0xFF38BDF8)),
                            ),
                            child: Text(
                              '${pin.boardLabel} (${pin.gpio})',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Color(0xFF38BDF8),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  pin.function,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  pin.wiring,
                                  style: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Discovered Peripherals List
            const Text(
              'DISCOVERED BLUETOOTH DEVICES',
              style: TextStyle(
                color: Color(0xFF94A3B8),
                fontWeight: FontWeight.w800,
                fontSize: 12,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 10),

            AnimatedBuilder(
              animation: Listenable.merge([
                _ble.isScanningNotifier,
                _ble.isConnectedNotifier,
                _ble.discoveredDevicesNotifier,
              ]),
              builder: (context, _) {
                final devices = _ble.discoveredDevicesNotifier.value;
                if (devices.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF334155)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_ble.isScanningNotifier.value)
                          const CircularProgressIndicator(color: Color(0xFF38BDF8))
                        else
                          const Icon(
                            Icons.bluetooth_searching,
                            color: Color(0xFF64748B),
                            size: 36,
                          ),
                        const SizedBox(height: 12),
                        Text(
                          _ble.isScanningNotifier.value
                              ? 'Scanning for ${NaviaBleProtocol.deviceName}...'
                              : 'No Bluetooth devices found. Tap Scan & Connect.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                        ),
                      ],
                    ),
                  );
                }

                return Column(
                  children: devices.map((item) {
                    final devName = item.device.platformName.isNotEmpty
                        ? item.device.platformName
                        : item.advertisementData.advName.isNotEmpty
                            ? item.advertisementData.advName
                            : 'Unknown Peripheral';
                    final isTarget = devName == NaviaBleProtocol.deviceName ||
                        devName.contains('NAVIA');

                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      decoration: BoxDecoration(
                        color: isTarget ? const Color(0xFF1E293B) : const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isTarget ? const Color(0xFF38BDF8) : const Color(0xFF334155),
                          width: isTarget ? 1.5 : 1.0,
                        ),
                      ),
                      child: ListTile(
                        leading: Icon(
                          isTarget ? Icons.watch_rounded : Icons.bluetooth,
                          color: isTarget ? const Color(0xFF38BDF8) : const Color(0xFF94A3B8),
                        ),
                        title: Text(
                          devName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          'ID: ${item.device.remoteId}  •  RSSI: ${item.rssi} dBm',
                          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                        ),
                        trailing: ElevatedButton(
                          onPressed: () => _ble.connectToDevice(item.device),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(84, 42),
                            backgroundColor: isTarget
                                ? const Color(0xFF0284C7)
                                : const Color(0xFF334155),
                            foregroundColor: Colors.white,
                          ),
                          child: const Text('Connect'),
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
