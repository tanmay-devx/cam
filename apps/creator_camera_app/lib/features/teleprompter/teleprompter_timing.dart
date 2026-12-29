/// Pure Dart timing & tokenization utilities for the Smart Teleprompter.
///
/// Kept free of Flutter imports so pacing math can be unit-tested directly.
library;

/// Splits raw script text into non-empty spoken word tokens.
List<String> tokenizeScriptWords(String text) {
  return text
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList(growable: false);
}

/// Computes natural display duration (in milliseconds) for a single [word]
/// at the given reading pace in words per minute ([wpm]).
///
/// Applies subtle human pauses for sentence endings, clauses, and long words.
int computeWordDurationMs(String word, double wpm) {
  final clampedWpm = wpm.clamp(35.0, 240.0);
  final baseMs = 60000.0 / clampedWpm;
  var multiplier = 1.0;

  if (word.endsWith('.') ||
      word.endsWith('!') ||
      word.endsWith('?') ||
      word.endsWith('।')) {
    multiplier = 1.55;
  } else if (word.endsWith(',') || word.endsWith(';') || word.endsWith(':')) {
    multiplier = 1.25;
  } else if (word.length > 9) {
    multiplier = 1.18;
  }

  return (baseMs * multiplier).round().clamp(180, 2600);
}

/// Estimates total remaining reading duration in milliseconds starting from
/// [fromIndex] through the end of [words].
int estimateRemainingMs(
  List<String> words, {
  required int fromIndex,
  required double wpm,
}) {
  if (words.isEmpty || fromIndex >= words.length) return 0;
  var total = 0;
  for (var i = fromIndex.clamp(0, words.length); i < words.length; i++) {
    total += computeWordDurationMs(words[i], wpm);
  }
  return total;
}

/// Formats milliseconds as `M:SS`.
String formatPromptDuration(int ms) {
  final seconds = (ms / 1000).ceil().clamp(0, 35999);
  final minutes = seconds ~/ 60;
  final rem = (seconds % 60).toString().padLeft(2, '0');
  return '$minutes:$rem';
}

/// Converts a saved `scrollSpeed` field into WPM (preserving v1 script compatibility).
double scrollSpeedToWpm(double scrollSpeed) {
  if (scrollSpeed >= 35.0 && scrollSpeed <= 240.0) {
    return scrollSpeed;
  }
  return 95.0;
}

/// Pure Dart hysteresis detector for Voice-Pause Auto-Cue driven by
/// `MediaRecorder.getMaxAmplitude()` (0..32767) during active recording.
final class VoicePauseDetector {
  VoicePauseDetector({
    this.speechThreshold = 1800,
    this.pauseDelayMs = 650,
    this.resumeHoldMs = 120,
  });

  int speechThreshold;
  final int pauseDelayMs;
  final int resumeHoldMs;

  bool _isSpeaking = true;
  int _silenceMs = 0;
  int _speechMs = 0;

  bool get isSpeaking => _isSpeaking;

  void reset({bool speaking = true}) {
    _isSpeaking = speaking;
    _silenceMs = 0;
    _speechMs = 0;
  }

  /// Processes a single amplitude sample and returns whether speaking state changed.
  bool update(int amplitude, {required int elapsedMs}) {
    final dt = elapsedMs.clamp(0, 2000);
    if (amplitude >= speechThreshold) {
      _silenceMs = 0;
      _speechMs += dt;
      if (!_isSpeaking && _speechMs >= resumeHoldMs) {
        _isSpeaking = true;
        return true;
      }
    } else {
      _speechMs = 0;
      _silenceMs += dt;
      if (_isSpeaking && _silenceMs >= pauseDelayMs) {
        _isSpeaking = false;
        return true;
      }
    }
    return false;
  }
}
