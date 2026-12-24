import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/editor/logic/edit_list.dart';
import 'package:micbol_player/features/editor/logic/wave_bars.dart';

Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

const talk = EditSource(uri: 'content://talk', title: 'Talk', duration: Duration(minutes: 10));
const song = EditSource(uri: 'content://song', title: 'Song', duration: Duration(minutes: 3));

void main() {
  group('keep / cut out', () {
    test('keep a part: only that part stays', () {
      final e = EditState.open(talk).keep(s(60), s(90));
      expect(e.segments, [Segment(0, s(60), s(90))]);
      expect(e.length, s(30));
      expect(e.isUnchanged, isFalse);
    });

    test('cut out the middle: the rest joins up; done twice on the result timeline', () {
      var e = EditState.open(talk).cutOut(s(60), s(120)); // 9 min left
      expect(e.segments, [Segment(0, Duration.zero, s(60)), Segment(0, s(120), s(600))]);
      expect(e.length, s(540));
      // Result 0:30–1:30 covers the old 0:30–1:00 and 2:00–2:30.
      e = e.cutOut(s(30), s(90));
      expect(e.segments, [Segment(0, Duration.zero, s(30)), Segment(0, s(150), s(600))]);
      expect(e.length, s(480));
    });

    test('keep across a join keeps pieces of both sides', () {
      final e = EditState.open(talk).cutOut(s(60), s(120)).keep(s(50), s(70));
      expect(e.segments, [Segment(0, s(50), s(60)), Segment(0, s(120), s(130))]);
    });

    test('cutting the very start or end works; pieces of the same file that meet become one', () {
      final start = EditState.open(talk).cutOut(Duration.zero, s(5));
      expect(start.segments, [Segment(0, s(5), s(600))]);
      final end = EditState.open(talk).cutOut(s(595), s(600));
      expect(end.segments, [Segment(0, Duration.zero, s(595))]);
    });

    test('refused: too short, outside, upside down, nothing left', () {
      final e = EditState.open(talk);
      expect(
        () => e.keep(s(10), s(10.05)),
        throwsA(isA<EditRefused>().having((r) => r.problem, 'problem', EditProblem.tooShort)),
      );
      expect(
        () => e.keep(s(20), s(10)),
        throwsA(isA<EditRefused>().having((r) => r.problem, 'problem', EditProblem.outside)),
      );
      expect(() => e.keep(s(590), s(601)), throwsA(isA<EditRefused>()));
      expect(
        () => e.cutOut(Duration.zero, s(600)),
        throwsA(isA<EditRefused>().having((r) => r.problem, 'problem', EditProblem.nothingLeft)),
      );
    });

    test('millisecond exact on a 3-hour file', () {
      const long = EditSource(uri: 'content://long', title: 'Long', duration: Duration(hours: 3, milliseconds: 7));
      final e = EditState.open(long)
          .keep(const Duration(hours: 2, minutes: 59, seconds: 59, milliseconds: 1), long.duration);
      expect(e.length, const Duration(seconds: 1, milliseconds: 6));
      expect(e.locate(Duration.zero).position, const Duration(hours: 2, minutes: 59, seconds: 59, milliseconds: 1));
    });
  });

  group('join + timeline', () {
    test('joining files adds them at the end; the same file twice is one source', () {
      final e = EditState.open(talk).keep(Duration.zero, s(30)).join(song).join(song);
      expect(e.sources, [talk, song]);
      expect(e.segments.map((x) => x.source), [0, 1, 1]);
      expect(e.length, s(30 + 180 + 180));
    });

    test('locate maps result time to the file and back', () {
      final e = EditState.open(talk).cutOut(s(60), s(120)).join(song);
      final a = e.locate(s(59));
      expect((a.segment, a.source, a.position), (0, 0, s(59)));
      final b = e.locate(s(60));
      expect((b.segment, b.source, b.position), (1, 0, s(120)));
      final c = e.locate(s(540 + 10));
      expect((c.segment, c.source, c.position), (2, 1, s(10)));
      expect(e.locate(e.length + s(5)).position, s(180), reason: 'past the end = the very end');
      expect(e.timelineOf(1, s(130)), s(70));
      expect(e.segmentStart(2), s(540));
    });
  });

  group('export pieces', () {
    test('unchanged file: one piece, no fades', () {
      final p = EditState.open(talk).exportSpecs().single;
      expect((p.start, p.end, p.fadeIn, p.fadeOut, p.gain), (Duration.zero, s(600), Duration.zero, Duration.zero, 1.0));
    });

    test('tiny fades at every cut edge, none at a file\'s real start/end', () {
      final specs = EditState.open(talk).cutOut(s(60), s(120)).exportSpecs();
      expect(specs[0].fadeIn, Duration.zero);
      expect(specs[0].fadeOut, autoFade);
      expect(specs[1].fadeIn, autoFade);
      expect(specs[1].fadeOut, Duration.zero);
    });

    test('the person\'s fades go on the first / last piece, at most half of it; volume on all', () {
      final e = EditState.open(talk).keep(s(100), s(104)).withFades(fadeIn: s(3), fadeOut: s(1)).withVolume(1.5);
      final p = e.exportSpecs().single;
      expect(p.fadeIn, s(2), reason: 'half of the 4 s piece');
      expect(p.fadeOut, s(1));
      expect(p.gain, 1.5);
    });

    test('WhatsApp Status: only the first 90 s, the fade out moves to the new end', () {
      final e = EditState.open(talk).cutOut(s(30), s(40)).withFades(fadeOut: s(2));
      final specs = e.exportSpecs(limit: whatsappStatusLimit);
      expect(specs.fold(Duration.zero, (sum, p) => sum + p.length), whatsappStatusLimit);
      expect(specs.last.end, s(100));
      expect(specs.last.fadeOut, s(2));
      // Shorter than 90 s: unchanged.
      expect(EditState.open(song).keep(Duration.zero, s(20)).exportSpecs(limit: whatsappStatusLimit).single.end, s(20));
    });
  });

  group('undo / redo', () {
    test('undo, redo, and a new step forgets what was undone', () {
      final a = EditState.open(talk);
      final b = a.keep(Duration.zero, s(100));
      final c = b.keep(Duration.zero, s(50));
      var h = EditHistory.start(a).push(b).push(c);
      expect(h.current, same(c));
      h = h.undo();
      expect(h.current, same(b));
      expect(h.canRedo, isTrue);
      h = h.redo();
      expect(h.current, same(c));
      h = h.undo().undo();
      expect(h.canUndo, isFalse);
      final d = a.cutOut(Duration.zero, s(1));
      h = h.push(d);
      expect(h.canRedo, isFalse);
      expect(h.states.length, 2);
    });

    test('keeps at most 50 steps back', () {
      var h = EditHistory.start(EditState.open(talk));
      for (var i = 0; i < 70; i++) {
        h = h.push(EditState.open(talk).keep(Duration.zero, s(100 + i)));
      }
      var steps = 0;
      while (h.canUndo) {
        h = h.undo();
        steps++;
      }
      expect(steps, EditHistory.maxSteps);
    });
  });

  group('names, quality, waveform bars', () {
    test('file names: unsafe characters go, never empty', () {
      expect(suggestedClipName('Money Talk: ep/12?'), 'Money Talk ep 12 (part)');
      expect(suggestedClipName('***'), 'My clip');
      expect(cleanFileName('  .hidden.m4a '), 'hidden');
    });

    test('size estimate: 64 kbps ≈ 0.5 MB per minute', () {
      expect(ExportQuality.small.estimateBytes(const Duration(minutes: 1)), closeTo(480000, 5000));
      expect(ExportQuality.high.kbps, 256);
    });

    test('bars follow the edit: removed parts are not drawn', () {
      // 10 blocks of 1 minute: block k has loudness k/10.
      final peaks = [for (var k = 0; k < 10; k++) k / 10];
      final e = EditState.open(talk).keep(s(540), s(600)); // last minute only
      final bars = waveBars(edit: e, peaksBySource: [peaks], from: Duration.zero, to: e.length, count: 4);
      expect(bars, everyElement(closeTo(0.9, 0.0001)));
      final whole = waveBars(
        edit: EditState.open(talk),
        peaksBySource: [peaks],
        from: Duration.zero,
        to: s(600),
        count: 10,
      );
      expect(whole, [for (var k = 0; k < 10; k++) closeTo(k / 10, 0.0001)]);
      expect(waveBars(edit: e, peaksBySource: [null], from: Duration.zero, to: e.length, count: 3), [0, 0, 0]);
    });

    test('peak blocks: 20 per second, between 200 and 20,000', () {
      expect(bucketsFor(s(5)), 200);
      expect(bucketsFor(s(60)), 1200);
      expect(bucketsFor(const Duration(hours: 3)), 20000);
    });
  });
}
