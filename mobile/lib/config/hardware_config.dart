/// Single source of truth for the NAVIA wearable hardware and BLE contract.
///
/// Mirrors `firmware/navia_wearable/config.h` and `navia_wearable.ino`.
/// If you change the firmware, update this file to match.
library;

/// BLE GATT identifiers exposed by the ESP32-WROOM-32 firmware.
class NaviaBleProtocol {
  NaviaBleProtocol._();

  static const String deviceName = 'NAVIA-Wearable';
  static const String serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';

  /// App -> ESP32. Properties: Write | WriteWithoutResponse.
  static const String rxCharacteristicUuid = 'beb5483e-36e1-4688-b7f5-ea07361b26a8';

  /// ESP32 -> App. Properties: Read | Notify. Payload: `OBSTACLE:<distance> cm`.
  static const String txCharacteristicUuid = 'beb5483f-36e1-4688-b7f5-ea07361b26a8';

  /// Prefix of the TX obstacle notification payload.
  static const String obstaclePrefix = 'OBSTACLE:';
}

/// Single-byte ASCII commands understood by the firmware, with their pulse timings.
enum WearableCommand {
  left('L', 'Left', 'Turn left', '1 pulse · 250 ms ON'),
  right('R', 'Right', 'Turn right', '2 pulses · 200 ms ON / 120 ms OFF'),
  arrived('A', 'Arrived', 'Arrived', '1 long pulse · 700 ms ON'),
  stop('S', 'Hazard Stop', 'Emergency stop / hazard', '4 rapid pulses · 90 ms ON / 70 ms OFF'),
  forward('F', 'Forward', 'Proceed forward', 'Logged only · no motor / LED actuation');

  const WearableCommand(this.code, this.shortLabel, this.description, this.pattern);

  /// ASCII byte written to the RX characteristic.
  final String code;
  final String shortLabel;
  final String description;
  final String pattern;

  /// Navigation cues are suppressed while the firmware's obstacle override is active.
  /// Only [stop] is allowed through.
  bool get isNavigationCue => this != WearableCommand.stop;

  static WearableCommand? fromCode(String code) {
    for (final c in WearableCommand.values) {
      if (c.code == code.toUpperCase()) return c;
    }
    return null;
  }
}

/// Obstacle-sensing and safety thresholds (HC-SR04).
class SafetyConfig {
  SafetyConfig._();

  static const double obstacleThresholdCm = 80.0;
  static const double minValidDistanceCm = 2.0;
  static const int ultrasonicPollIntervalMs = 60; // ~16.7 Hz
  static const int hazardDebounceMs = 1200; // Firmware re-alert interval

  /// App clears the hazard banner if no new `OBSTACLE` notification arrives in this window.
  static const Duration hazardAutoClear = Duration(milliseconds: 1500);
}

/// BLE scan / reconnect timing used by the app.
class BleTimingConfig {
  BleTimingConfig._();

  static const Duration scanTimeout = Duration(seconds: 6);
  static const Duration connectTimeout = Duration(seconds: 8);
  static const Duration reconnectInterval = Duration(seconds: 8);
}

/// One wired connection on the wearable breadboard.
class HardwarePin {
  final String boardLabel;
  final int gpio;
  final String function;
  final String wiring;

  const HardwarePin({
    required this.boardLabel,
    required this.gpio,
    required this.function,
    required this.wiring,
  });
}

/// Finalized wearable circuit (ESP32-WROOM-32 DevKit on breadboard).
class HardwareProfile {
  HardwareProfile._();

  static const String microcontroller = 'ESP32-WROOM-32 DevKit (ESP32 Dev Module)';
  static const String power = '5V USB power bank · shared common GND rail';
  static const String bootBehavior = '120 ms confirmation buzz + LED flash, then BLE advertising';

  static const HardwarePin hapticPin = HardwarePin(
    boardLabel: 'D18',
    gpio: 18,
    function: 'Haptic motor + parallel red LED',
    wiring: '3V coin motor on 3V3, BC547 NPN low-side switch (1 kΩ base), '
        '1N4007 flyback diode · Red LED + 220 Ω to GND in parallel',
  );

  static const HardwarePin ultrasonicTrigPin = HardwarePin(
    boardLabel: 'D19',
    gpio: 19,
    function: 'HC-SR04 TRIG',
    wiring: 'HC-SR04 powered from VIN (5V)',
  );

  static const HardwarePin ultrasonicEchoPin = HardwarePin(
    boardLabel: 'D21',
    gpio: 21,
    function: 'HC-SR04 ECHO',
    wiring: '1 kΩ / 2 kΩ (or 2.2 kΩ) divider steps 5V echo down to ~3.3V',
  );

  static const List<HardwarePin> pins = [hapticPin, ultrasonicTrigPin, ultrasonicEchoPin];
}
