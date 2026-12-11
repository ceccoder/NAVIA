import 'package:flutter/material.dart';

import '../config/hardware_config.dart';
import '../services/ble/ble_service.dart';

/// Collapsible hardware verification panel for testing the ESP32-WROOM-32
/// single coin motor + parallel red LED on GPIO 18 and viewing live telemetry.
class HapticTestPanel extends StatefulWidget {
  final bool isBleConnected;
  final bool isHazardOverrideActive;
  final String lastCommandTelemetry;
  final ObstacleAlert? lastObstacleAlert;
  final void Function(WearableCommand command) onSendTestCommand;

  const HapticTestPanel({
    super.key,
    required this.isBleConnected,
    required this.isHazardOverrideActive,
    required this.lastCommandTelemetry,
    required this.lastObstacleAlert,
    required this.onSendTestCommand,
  });

  @override
  State<HapticTestPanel> createState() => _HapticTestPanelState();
}

class _HapticTestPanelState extends State<HapticTestPanel> {
  bool _isExpanded = false;

  static const _testButtons = <_TestCueSpec>[
    _TestCueSpec(
      command: WearableCommand.left,
      label: 'Left (L)',
      timing: '1×250 ms',
      icon: Icons.turn_left_rounded,
      color: Color(0xFF0284C7),
      semanticHint: 'Trigger 1 crisp pulse on motor and red LED',
    ),
    _TestCueSpec(
      command: WearableCommand.right,
      label: 'Right (R)',
      timing: '2×200 ms',
      icon: Icons.turn_right_rounded,
      color: Color(0xFF4F46E5),
      semanticHint: 'Trigger 2 pulses on motor and red LED',
    ),
    _TestCueSpec(
      command: WearableCommand.arrived,
      label: 'Arrived (A)',
      timing: '700 ms',
      icon: Icons.flag_rounded,
      color: Color(0xFF059669),
      semanticHint: 'Trigger 1 long continuous arrival pulse',
    ),
    _TestCueSpec(
      command: WearableCommand.stop,
      label: 'Hazard Stop (S)',
      timing: '4×90 ms',
      icon: Icons.warning_amber_rounded,
      color: Color(0xFFDC2626),
      semanticHint: 'Trigger 4 rapid warning bursts',
    ),
    _TestCueSpec(
      command: WearableCommand.forward,
      label: 'Forward (F)',
      timing: 'Log only',
      icon: Icons.straight_rounded,
      color: Color(0xFF334155),
      semanticHint: 'Send forward command without motor actuation',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final obstacleText = widget.lastObstacleAlert?.rawPayload ?? 'None';

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withOpacity(0.95),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isExpanded ? const Color(0xFF38BDF8) : const Color(0xFF334155),
          width: 1.2,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            toggled: _isExpanded,
            label: 'Haptic and Sensor Test Panel',
            hint: _isExpanded ? 'Double tap to collapse' : 'Double tap to expand',
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.vibration_rounded,
                        color: Color(0xFF38BDF8),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Haptic & Sensor Test Panel',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          widget.isBleConnected ? 'D18/D19/D21' : 'OFFLINE',
                          style: TextStyle(
                            color: widget.isBleConnected
                                ? const Color(0xFF38BDF8)
                                : const Color(0xFFF43F5E),
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        _isExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                        color: const Color(0xFF94A3B8),
                        size: 22,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_isExpanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Divider(color: Color(0xFF1E293B), height: 12),

                  // Live Telemetry Readout
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF334155)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TelemetryRow(
                          label: 'Last Sent',
                          value: widget.lastCommandTelemetry,
                          valueColor: const Color(0xFF38BDF8),
                        ),
                        const SizedBox(height: 4),
                        _TelemetryRow(
                          label: 'Last TX Alert',
                          value: obstacleText,
                          valueColor: widget.isHazardOverrideActive
                              ? const Color(0xFFF87171)
                              : const Color(0xFFE2E8F0),
                        ),
                        const SizedBox(height: 4),
                        _TelemetryRow(
                          label: 'Safety Override',
                          value: widget.isHazardOverrideActive
                              ? 'ACTIVE (< ${SafetyConfig.obstacleThresholdCm.toInt()} cm · Nav Paused)'
                              : 'Clear (Threshold < ${SafetyConfig.obstacleThresholdCm.toInt()} cm)',
                          valueColor: widget.isHazardOverrideActive
                              ? const Color(0xFFF87171)
                              : const Color(0xFF34D399),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 10),

                  // Manual Haptic & LED Cue Verification Buttons
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _testButtons.map((spec) {
                      return Semantics(
                        button: true,
                        label: '${spec.label}, ${spec.semanticHint}',
                        child: ElevatedButton(
                          onPressed: () => widget.onSendTestCommand(spec.command),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: spec.color,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(104, 48),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(spec.icon, size: 18),
                              const SizedBox(width: 6),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    spec.label,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    spec.timing,
                                    style: const TextStyle(
                                      fontSize: 10,
                                      color: Colors.white70,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 8),
                  const Text(
                    'ESP32-WROOM-32 · D18 Coin Motor (BC547 + 1N4007) + Red LED · D19/D21 HC-SR04',
                    style: TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _TestCueSpec {
  final WearableCommand command;
  final String label;
  final String timing;
  final IconData icon;
  final Color color;
  final String semanticHint;

  const _TestCueSpec({
    required this.command,
    required this.label,
    required this.timing,
    required this.icon,
    required this.color,
    required this.semanticHint,
  });
}

class _TelemetryRow extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _TelemetryRow({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 102,
          child: Text(
            '$label:',
            style: const TextStyle(
              color: Color(0xFF94A3B8),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
