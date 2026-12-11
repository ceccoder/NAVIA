import 'package:flutter/material.dart';

import '../config/hardware_config.dart';
import '../models/navigation_models.dart';
import '../services/ble/ble_service.dart';
import 'haptic_test_panel.dart';

/// Accessible High-Contrast Directional Heads-Up Display (HUD).
///
/// Pure presentation component: receives reactive BLE, obstacle, voice, and
/// navigation props and emits callbacks upward without raw BLE calls.
class DirectionHud extends StatelessWidget {
  final NavigationStep? currentStep;
  final int currentStepIndex;
  final int totalSteps;
  final ObstacleAlert? activeObstacleAlert;
  final ObstacleAlert? lastObstacleAlert;
  final BleConnectionStatus bleStatus;
  final String? connectedDeviceName;
  final String lastCommandTelemetry;
  final VoidCallback onNextStep;
  final VoidCallback onPreviousStep;
  final VoidCallback onRepeatAudio;
  final bool isListeningVoice;
  final String voiceTranscript;
  final VoidCallback onToggleVoiceCommand;
  final VoidCallback onQuickScanConnect;
  final VoidCallback onOpenBleSetup;
  final void Function(WearableCommand command) onSendTestCommand;

  const DirectionHud({
    super.key,
    required this.currentStep,
    required this.currentStepIndex,
    required this.totalSteps,
    required this.activeObstacleAlert,
    required this.lastObstacleAlert,
    required this.bleStatus,
    required this.connectedDeviceName,
    required this.lastCommandTelemetry,
    required this.onNextStep,
    required this.onPreviousStep,
    required this.onRepeatAudio,
    this.isListeningVoice = false,
    this.voiceTranscript = '',
    required this.onToggleVoiceCommand,
    required this.onQuickScanConnect,
    required this.onOpenBleSetup,
    required this.onSendTestCommand,
  });

  IconData _getTurnIcon(String turnType) {
    switch (turnType) {
      case 'LEFT':
        return Icons.turn_left_rounded;
      case 'RIGHT':
        return Icons.turn_right_rounded;
      case 'STRAIGHT':
        return Icons.straight_rounded;
      case 'ELEVATOR_UP':
      case 'ELEVATOR_DOWN':
        return Icons.elevator_rounded;
      case 'STAIRS_UP':
      case 'STAIRS_DOWN':
        return Icons.stairs_rounded;
      case 'ARRIVE':
        return Icons.check_circle_rounded;
      default:
        return Icons.navigation_rounded;
    }
  }

  Color _getTurnColor(String turnType) {
    switch (turnType) {
      case 'LEFT':
        return const Color(0xFF38BDF8);
      case 'RIGHT':
        return const Color(0xFF818CF8);
      case 'STRAIGHT':
        return const Color(0xFF34D399);
      case 'ELEVATOR_UP':
      case 'ELEVATOR_DOWN':
        return const Color(0xFFFBBF24);
      case 'ARRIVE':
        return const Color(0xFF10B981);
      default:
        return const Color(0xFF38BDF8);
    }
  }

  @override
  Widget build(BuildContext context) {
    final step = currentStep;
    final hazard = activeObstacleAlert;
    final hasObstacle = hazard != null;
    final isConnected = bleStatus == BleConnectionStatus.connected;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Real-Time Ultrasonic Obstacle Safety Override Banner (< 80 cm)
        if (hasObstacle)
          Semantics(
            liveRegion: true,
            label:
                'Obstacle ahead at ${hazard.distanceCm} centimeters. Navigation cues paused.',
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFDC2626),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white70, width: 1.5),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x88DC2626),
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.white, size: 38),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'OBSTACLE AHEAD — ${hazard.distanceCm} cm (< ${SafetyConfig.obstacleThresholdCm.toInt()} cm)',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'Navigation cues paused · Rapid warning active on wearable',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Live Voice Command Listening Banner
        if (isListeningVoice)
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A).withOpacity(0.95),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF38BDF8), width: 1.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x4438BDF8),
                  blurRadius: 14,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.mic_rounded, color: Color(0xFF38BDF8), size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    voiceTranscript.isNotEmpty
                        ? '"$voiceTranscript"'
                        : 'Listening... Say "Navigate to Room 214", "Next", or "Wheelchair on"',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Collapsible Live Hardware & Haptic Verification Panel
        HapticTestPanel(
          isBleConnected: isConnected,
          isHazardOverrideActive: hasObstacle,
          lastCommandTelemetry: lastCommandTelemetry,
          lastObstacleAlert: lastObstacleAlert,
          onSendTestCommand: onSendTestCommand,
        ),

        // Main Turn Direction Card
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF1E293B).withOpacity(0.95),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF334155), width: 1.5),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header row: Step count + BLE status / 1-tap Scan & Connect
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF475569)),
                    ),
                    child: Text(
                      'STEP ${currentStepIndex + 1} OF ${totalSteps == 0 ? 1 : totalSteps}',
                      style: const TextStyle(
                        color: Color(0xFFCBD5E1),
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _BleStatusChip(
                      bleStatus: bleStatus,
                      connectedDeviceName: connectedDeviceName,
                      onQuickScanConnect: onQuickScanConnect,
                      onOpenBleSetup: onOpenBleSetup,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Direction Icon and Instruction Text
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: step != null
                          ? _getTurnColor(step.turnType).withOpacity(0.18)
                          : const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: step != null ? _getTurnColor(step.turnType) : Colors.transparent,
                        width: 2,
                      ),
                    ),
                    child: Icon(
                      step != null ? _getTurnIcon(step.turnType) : Icons.navigation_rounded,
                      color: step != null ? _getTurnColor(step.turnType) : Colors.white70,
                      size: 36,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step?.instruction ?? 'Acquiring route and signs...',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.3,
                          ),
                        ),
                        if (step != null && step.distanceMeters > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Distance: ${step.distanceMeters.toStringAsFixed(1)} m  •  Floor ${step.floor}',
                            style: const TextStyle(
                              color: Color(0xFF38BDF8),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Accessible Control Actions (Minimum 48x48 dp touch targets)
              Row(
                children: [
                  Semantics(
                    button: true,
                    label: 'Previous step',
                    child: IconButton.filledTonal(
                      onPressed: currentStepIndex > 0 ? onPreviousStep : null,
                      icon: const Icon(Icons.arrow_back),
                      tooltip: 'Previous Step',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        backgroundColor: const Color(0xFF334155),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: 'Repeat voice instruction and haptic cue',
                    child: IconButton.filledTonal(
                      onPressed: onRepeatAudio,
                      icon: const Icon(Icons.volume_up_rounded),
                      tooltip: 'Repeat Voice Instruction',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Semantics(
                    button: true,
                    label: isListeningVoice ? 'Stop voice command' : 'Start voice command',
                    child: IconButton.filledTonal(
                      onPressed: onToggleVoiceCommand,
                      icon: Icon(isListeningVoice ? Icons.mic_rounded : Icons.mic_none_rounded),
                      tooltip: isListeningVoice ? 'Stop Listening' : 'Voice Command',
                      style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        backgroundColor: isListeningVoice
                            ? const Color(0xFFDC2626)
                            : const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: currentStepIndex >= totalSteps - 1 ? 'Arrived' : 'Next step',
                      child: ElevatedButton.icon(
                        onPressed: currentStepIndex < totalSteps - 1 ? onNextStep : null,
                        icon: const Icon(Icons.arrow_forward_rounded),
                        label: Text(
                          currentStepIndex >= totalSteps - 1 ? 'ARRIVED' : 'NEXT STEP',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                        style: ElevatedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BleStatusChip extends StatelessWidget {
  final BleConnectionStatus bleStatus;
  final String? connectedDeviceName;
  final VoidCallback onQuickScanConnect;
  final VoidCallback onOpenBleSetup;

  const _BleStatusChip({
    required this.bleStatus,
    required this.connectedDeviceName,
    required this.onQuickScanConnect,
    required this.onOpenBleSetup,
  });

  @override
  Widget build(BuildContext context) {
    final isConnected = bleStatus == BleConnectionStatus.connected;
    final isBusy = bleStatus == BleConnectionStatus.scanning ||
        bleStatus == BleConnectionStatus.connecting;

    if (isConnected) {
      return Semantics(
        button: true,
        label: 'Connected to ${connectedDeviceName ?? NaviaBleProtocol.deviceName}. Open BLE setup.',
        child: InkWell(
          onTap: onOpenBleSetup,
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0x2210B981),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF10B981)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.bluetooth_connected, color: Color(0xFF10B981), size: 14),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    'Connected to ${connectedDeviceName ?? NaviaBleProtocol.deviceName}',
                    style: const TextStyle(
                      color: Color(0xFF34D399),
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: Text(
            bleStatus == BleConnectionStatus.connecting
                ? 'Connecting...'
                : bleStatus == BleConnectionStatus.scanning
                    ? 'Scanning...'
                    : 'Disconnected',
            style: TextStyle(
              color: isBusy ? const Color(0xFFFBBF24) : const Color(0xFFF87171),
              fontWeight: FontWeight.w800,
              fontSize: 11,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Semantics(
          button: true,
          label: 'Scan and Connect to wearable',
          child: InkWell(
            onTap: isBusy ? onOpenBleSetup : onQuickScanConnect,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF0284C7),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                isBusy ? 'Setup' : 'Scan & Connect',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
