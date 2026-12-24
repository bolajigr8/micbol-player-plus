import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/player/data/player_rules.dart';

void main() {
  const min = Duration(minutes: 1);
  const sec = Duration(seconds: 1);

  group('ResumeRules', () {
    test('only files of 10 minutes or more are remembered', () {
      expect(ResumeRules.tracks(min * 9 + sec * 59), isFalse);
      expect(ResumeRules.tracks(min * 10), isTrue);
      expect(ResumeRules.tracks(null), isFalse);
    });

    test('start point: 3 s before the saved place; nothing near the start or the end', () {
      expect(ResumeRules.startFrom(min * 12, min * 60), min * 12 - sec * 3);
      expect(ResumeRules.startFrom(sec * 20, min * 60), isNull);
      expect(ResumeRules.startFrom(min * 60 - sec * 10, min * 60), isNull, reason: 'finished');
      expect(ResumeRules.startFrom(null, min * 60), isNull);
      expect(ResumeRules.startFrom(min * 5, null), min * 5 - sec * 3, reason: 'unknown length: still resume');
    });

    test('save in the middle; not at the very start or end', () {
      expect(ResumeRules.shouldSave(min * 5, min * 30), isTrue);
      expect(ResumeRules.shouldSave(sec * 10, min * 30), isFalse);
      expect(ResumeRules.shouldSave(min * 30 - sec * 5, min * 30), isFalse);
      expect(ResumeRules.isFinished(min * 30 - sec * 5, min * 30), isTrue);
      expect(ResumeRules.shouldSave(min * 3, min * 5), isFalse, reason: 'short song');
    });
  });

  test('speed labels', () {
    expect(speedLabel(1.0), '×1');
    expect(speedLabel(1.25), '×1.25');
    expect(speedLabel(0.5), '×0.5');
    expect(playbackSpeeds, contains(1.0));
  });

  test('sleep timer remaining time never goes below zero', () {
    final start = DateTime(2026, 1, 1, 22);
    final timer = SleepTimer.after(const Duration(minutes: 30), start);
    expect(timer.remaining(start.add(const Duration(minutes: 10))), const Duration(minutes: 20));
    expect(timer.remaining(start.add(const Duration(hours: 1))), Duration.zero);
    expect(const SleepTimer.endOfItem().remaining(start), isNull);
  });

  test('A-B button: A, then B, then off; B before A moves A', () {
    var ab = const AbLoop().tap(sec * 10);
    expect(ab.a, sec * 10);
    expect(ab.isActive, isFalse);
    expect(ab.tap(sec * 5).a, sec * 5, reason: 'B before A: start again from the new A');
    ab = ab.tap(sec * 20);
    expect(ab.isActive, isTrue);
    expect(ab.b, sec * 20);
    expect(ab.tap(sec * 30).isActive, isFalse);
    expect(ab.tap(sec * 30).a, isNull);
  });
}
