import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/video/data/video_rules.dart';

void main() {
  test('Fit screen chip cycles fit → fill → 16:9 → 4:3 → fit', () {
    expect(VideoFit.fit.next, VideoFit.fill);
    expect(VideoFit.fill.next, VideoFit.wide);
    expect(VideoFit.wide.next, VideoFit.classic);
    expect(VideoFit.classic.next, VideoFit.fit);
    expect(VideoFit.wide.aspectRatio, closeTo(1.778, 0.001));
    expect(VideoFit.fit.aspectRatio, isNull);
  });

  test('track names: title, else language name, else "Track n"', () {
    expect(trackLabel('Director comments', 'eng', 1), 'Director comments');
    expect(trackLabel(null, 'eng', 1), 'English');
    expect(trackLabel('  ', 'yor', 2), 'Yoruba');
    expect(trackLabel(null, 'xx', 3), 'XX');
    expect(trackLabel(null, null, 4), 'Track 4');
  });

  test('sideways swipe: full width = 90 s on long videos, half the length on short ones, never outside', () {
    const hour = Duration(hours: 1);
    expect(
      seekTarget(from: const Duration(minutes: 10), dx: 400, width: 800, length: hour),
      const Duration(minutes: 10, seconds: 45),
    );
    expect(seekTarget(from: const Duration(seconds: 20), dx: -800, width: 800, length: hour), Duration.zero);
    // 60 s clip: full width = 30 s.
    expect(
      seekTarget(from: const Duration(seconds: 10), dx: 800, width: 800, length: const Duration(seconds: 60)),
      const Duration(seconds: 40),
    );
    expect(
      seekTarget(from: const Duration(seconds: 50), dx: 800, width: 800, length: const Duration(seconds: 60)),
      const Duration(seconds: 60),
    );
    expect(seekTarget(from: const Duration(seconds: 5), dx: 100, width: 0, length: hour), const Duration(seconds: 5));
  });

  test('up/down swipe: up = more, 80 % of the height spans everything, stays 0…1', () {
    expect(levelAfterSwipe(from: 0.5, dy: -400, height: 1000), closeTo(1.0, 0.0001));
    expect(levelAfterSwipe(from: 0.5, dy: 200, height: 1000), closeTo(0.25, 0.0001));
    expect(levelAfterSwipe(from: 0.9, dy: -1000, height: 1000), 1.0);
    expect(levelAfterSwipe(from: 0.1, dy: 1000, height: 1000), 0.0);
  });

  test('subtitle delay label', () {
    expect(delayLabel(Duration.zero), '0 s');
    expect(delayLabel(const Duration(milliseconds: 500)), '+0.5 s');
    expect(delayLabel(const Duration(milliseconds: -1250)), '−1.25 s');
    expect(delayLabel(const Duration(seconds: 2)), '+2 s');
  });

  test('subtitle files are recognised by name or by their text', () {
    expect(looksLikeSubtitles('Movie.SRT', '1\n00:00:01,000 --> 00:00:02,000\nHi'), isTrue);
    expect(looksLikeSubtitles('download.bin', '1\n00:00:01,000 --> 00:00:02,000\nHi'), isTrue);
    expect(looksLikeSubtitles('film.txt', '[Script Info]\nTitle: x'), isTrue);
    expect(looksLikeSubtitles('song.mp3', 'ID3...garbage'), isFalse);
    expect(looksLikeSubtitles('empty.srt', '   '), isFalse);
  });
}
