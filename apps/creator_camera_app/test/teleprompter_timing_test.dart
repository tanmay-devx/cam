import 'package:creator_camera_app/features/teleprompter/teleprompter_timing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tokenizeScriptWords strips whitespace and empty lines', () {
    final words = tokenizeScriptWords('  Hello   world!\n\nNext   line.  ');
    expect(words, ['Hello', 'world!', 'Next', 'line.']);
  });

  test(
    'computeWordDurationMs scales inversely with WPM and pauses on punctuation',
    () {
      final slow = computeWordDurationMs('hello', 60);
      final fast = computeWordDurationMs('hello', 180);
      expect(slow, greaterThan(fast));
      expect(slow, 1000);

      final period = computeWordDurationMs('done.', 120);
      final comma = computeWordDurationMs('well,', 120);
      final plain = computeWordDurationMs('well', 120);
      expect(period, greaterThan(comma));
      expect(comma, greaterThan(plain));
    },
  );

  test('computeWordDurationMs supports Devanagari danda pause', () {
    final danda = computeWordDurationMs('है।', 100);
    final plain = computeWordDurationMs('है', 100);
    expect(danda, greaterThan(plain));
  });

  test('estimateRemainingMs decreases as index advances', () {
    final words = ['one', 'two', 'three', 'four'];
    final full = estimateRemainingMs(words, fromIndex: 0, wpm: 120);
    final half = estimateRemainingMs(words, fromIndex: 2, wpm: 120);
    final end = estimateRemainingMs(words, fromIndex: 4, wpm: 120);
    expect(full, greaterThan(half));
    expect(half, greaterThan(0));
    expect(end, 0);
  });

  test('formatPromptDuration formats cleanly', () {
    expect(formatPromptDuration(0), '0:00');
    expect(formatPromptDuration(12500), '0:13');
    expect(formatPromptDuration(65000), '1:05');
  });
}
