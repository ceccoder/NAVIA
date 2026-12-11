import '../../config/hardware_config.dart';
import '../../models/navigation_models.dart';
import '../ble/ble_service.dart';

/// Maps turn-by-turn [NavigationStep] transitions to firmware haptic cues
/// (`L`, `R`, `A`, `F`) and deduplicates consecutive identical emissions.
class NavigationCueDispatcher {
  final BleService _ble;

  String? _lastRouteKey;
  int? _lastStepIndex;
  WearableCommand? _lastCommand;

  NavigationCueDispatcher({BleService? bleService}) : _ble = bleService ?? BleService();

  /// Translates a backend [NavigationStep] into a finalized [WearableCommand].
  ///
  /// Ensures `ARRIVE` always emits `'A'` (700 ms long pulse) even if an older
  /// backend server returns `'S'`.
  static WearableCommand resolveCommand(NavigationStep step) {
    final turn = step.turnType.toUpperCase();
    if (turn == 'ARRIVE') {
      return WearableCommand.arrived;
    }

    final parsed = WearableCommand.fromCode(step.bleCommand);
    if (parsed != null) {
      return parsed;
    }

    switch (turn) {
      case 'LEFT':
        return WearableCommand.left;
      case 'RIGHT':
        return WearableCommand.right;
      default:
        return WearableCommand.forward;
    }
  }

  /// Dispatches the haptic cue for [step] unless the same `(routeKey, stepIndex, command)`
  /// was already dispatched, or if [force] is true (e.g. user tapped Repeat).
  Future<CommandSendResult?> dispatchStep(
    NavigationStep step, {
    required String routeKey,
    bool force = false,
  }) async {
    final command = resolveCommand(step);

    final isDuplicate = !force &&
        _lastRouteKey == routeKey &&
        _lastStepIndex == step.stepIndex &&
        _lastCommand == command;

    if (isDuplicate) {
      return null;
    }

    final result = await _ble.sendNavCommand(command);

    // Record only when actually sent so a transiently paused or disconnected cue
    // can be retried once clear.
    if (result == CommandSendResult.sent) {
      _lastRouteKey = routeKey;
      _lastStepIndex = step.stepIndex;
      _lastCommand = command;
    }

    return result;
  }

  /// Clears deduplication state when starting or resetting a route.
  void reset() {
    _lastRouteKey = null;
    _lastStepIndex = null;
    _lastCommand = null;
  }
}
