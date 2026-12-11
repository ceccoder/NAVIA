import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../models/navigation_models.dart';

/// Supported hands-free voice command actions.
enum VoiceCommandAction {
  navigate,
  nextStep,
  previousStep,
  repeat,
  wheelchairOn,
  wheelchairOff,
  stop,
  unknown,
}

/// Structured result of parsing a spoken transcript.
class ParsedVoiceCommand {
  final VoiceCommandAction action;
  final String rawTranscript;
  final String? destination;

  const ParsedVoiceCommand({
    required this.action,
    required this.rawTranscript,
    this.destination,
  });
}

/// Speech-to-Text service for hands-free indoor navigation commands.
class VoiceCommandService {
  static final VoiceCommandService _instance = VoiceCommandService._internal();
  factory VoiceCommandService() => _instance;
  VoiceCommandService._internal();

  final SpeechToText _speech = SpeechToText();
  bool _isInitialized = false;

  final ValueNotifier<bool> isListeningNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String> transcriptNotifier = ValueNotifier<String>('');

  bool get isListening => isListeningNotifier.value;

  /// Requests microphone permission and initializes the speech engine.
  Future<bool> init() async {
    if (_isInitialized) return true;

    final micStatus = await Permission.microphone.request();
    if (!micStatus.isGranted) {
      debugPrint('[VOICE] Microphone permission denied');
      return false;
    }

    try {
      _isInitialized = await _speech.initialize(
        onStatus: (status) {
          debugPrint('[VOICE] Status: $status');
          if (status == 'done' || status == 'notListening') {
            isListeningNotifier.value = false;
          }
        },
        onError: (error) {
          debugPrint('[VOICE] Error: ${error.errorMsg}');
          isListeningNotifier.value = false;
        },
      );
      return _isInitialized;
    } catch (e) {
      debugPrint('[VOICE] Initialization failed: $e');
      return false;
    }
  }

  /// Starts listening for a voice command and invokes [onFinalTranscript] when finalized.
  Future<bool> startListening({
    required void Function(String transcript) onFinalTranscript,
  }) async {
    final ready = await init();
    if (!ready) return false;

    transcriptNotifier.value = '';
    isListeningNotifier.value = true;

    try {
      await _speech.listen(
        listenFor: const Duration(seconds: 8),
        pauseFor: const Duration(seconds: 3),
        onResult: (SpeechRecognitionResult result) {
          final words = result.recognizedWords.trim();
          transcriptNotifier.value = words;
          if (result.finalResult) {
            isListeningNotifier.value = false;
            if (words.isNotEmpty) {
              onFinalTranscript(words);
            }
          }
        },
      );
      return true;
    } catch (e) {
      debugPrint('[VOICE] Listen error: $e');
      isListeningNotifier.value = false;
      return false;
    }
  }

  /// Stops active speech listening.
  Future<void> stopListening() async {
    try {
      await _speech.stop();
    } catch (e) {
      debugPrint('[VOICE] Stop error: $e');
    } finally {
      isListeningNotifier.value = false;
    }
  }

  /// Parses a spoken phrase into a navigation or control command.
  static ParsedVoiceCommand parseCommand(
    String transcript,
    List<NavNode> availableNodes,
  ) {
    final cleaned = _normalize(transcript);
    if (cleaned.isEmpty) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.unknown,
        rawTranscript: transcript,
      );
    }

    // 1. Step & mode control commands
    if (cleaned == 'next' || cleaned.contains('next step')) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.nextStep,
        rawTranscript: transcript,
      );
    }
    if (cleaned == 'previous' ||
        cleaned == 'back' ||
        cleaned.contains('previous step') ||
        cleaned.contains('go back')) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.previousStep,
        rawTranscript: transcript,
      );
    }
    if (cleaned == 'repeat' ||
        cleaned.contains('repeat instruction') ||
        cleaned.contains('say again')) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.repeat,
        rawTranscript: transcript,
      );
    }
    if (cleaned.contains('wheelchair off') ||
        cleaned.contains('disable wheelchair') ||
        cleaned.contains('allow stairs')) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.wheelchairOff,
        rawTranscript: transcript,
      );
    }
    if (cleaned.contains('wheelchair') || cleaned.contains('avoid stairs')) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.wheelchairOn,
        rawTranscript: transcript,
      );
    }
    if (cleaned == 'stop' || cleaned == 'halt' || cleaned == 'cancel') {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.stop,
        rawTranscript: transcript,
      );
    }

    // 2. Extract destination from navigation phrases
    const prefixes = [
      'navigate to ',
      'take me to ',
      'directions to ',
      'route to ',
      'go to ',
      'head to ',
      'walk to ',
      'where is ',
      'find ',
    ];

    String query = cleaned;
    bool hadNavPrefix = false;
    for (final prefix in prefixes) {
      if (query.startsWith(prefix)) {
        query = query.substring(prefix.length).trim();
        hadNavPrefix = true;
        break;
      }
    }

    // Strip leading articles ("the pharmacy" -> "pharmacy")
    for (final article in ['the ', 'a ', 'an ']) {
      if (query.startsWith(article)) {
        query = query.substring(article.length).trim();
        break;
      }
    }

    // 3. Match against known building nodes (label, id, or OCR signs)
    final matchedNode = _matchNode(query, availableNodes);
    if (matchedNode != null) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.navigate,
        rawTranscript: transcript,
        destination: matchedNode.label,
      );
    }

    // If user explicitly said "navigate to <X>", pass <X> to backend resolver
    if (hadNavPrefix && query.isNotEmpty) {
      return ParsedVoiceCommand(
        action: VoiceCommandAction.navigate,
        rawTranscript: transcript,
        destination: query,
      );
    }

    return ParsedVoiceCommand(
      action: VoiceCommandAction.unknown,
      rawTranscript: transcript,
    );
  }

  static NavNode? _matchNode(String query, List<NavNode> nodes) {
    if (query.isEmpty) return null;
    final compactQuery = query.replaceAll(' ', '');

    // Exact match first
    for (final node in nodes) {
      final candidates = [node.label, node.id, ...node.signs];
      for (final raw in candidates) {
        final norm = _normalize(raw);
        if (norm == query || norm.replaceAll(' ', '') == compactQuery) {
          return node;
        }
      }
    }

    // Substring match (prefer longest matching candidate)
    NavNode? bestNode;
    int bestLen = 0;
    for (final node in nodes) {
      final candidates = [node.label, ...node.signs];
      for (final raw in candidates) {
        final norm = _normalize(raw);
        final compactNorm = norm.replaceAll(' ', '');
        if (norm.isEmpty) continue;
        final isMatch = norm.contains(query) ||
            query.contains(norm) ||
            compactNorm.contains(compactQuery) ||
            compactQuery.contains(compactNorm);
        if (isMatch && norm.length > bestLen) {
          bestLen = norm.length;
          bestNode = node;
        }
      }
    }
    return bestNode;
  }

  static String _normalize(String input) {
    return input
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }
}
