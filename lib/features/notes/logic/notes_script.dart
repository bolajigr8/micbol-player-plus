/// Reads notes text (from a PDF, a text file or pasted) into what the voice says and where it pauses (D-37).
///
/// Pauses come from the layout by themselves (paragraphs, titles, lists, sections) and from marks the person (or the
/// AI that made the PDF) can add. Marks are never read out:
///   [pause]  1 second · [pause 3]  3 seconds · [slow] … [/slow] slower · [repeat] … [/repeat] said twice ·
///   [repeat 3] … [/repeat] said 3 times (at most [NotesPauses.mostRepeats])
///   "---" alone on a line = new section · "# Title" = a title · "- item" = a list item
/// Pure Dart (no Flutter).
library;

/// One step of the audio: words to say, or a silence.
sealed class ScriptPart {
  const ScriptPart();
}

final class SpeakPart extends ScriptPart {
  const SpeakPart(this.text, {this.slow = false, this.heading = false});

  final String text;
  final bool slow;
  final bool heading;

  @override
  bool operator ==(Object other) =>
      other is SpeakPart && other.text == text && other.slow == slow && other.heading == heading;

  @override
  int get hashCode => Object.hash(text, slow, heading);

  @override
  String toString() => 'Say(${slow ? 'slow ' : ''}${heading ? 'title ' : ''}"$text")';
}

final class PausePart extends ScriptPart {
  const PausePart(this.length);

  final Duration length;

  @override
  bool operator ==(Object other) => other is PausePart && other.length == length;

  @override
  int get hashCode => length.hashCode;

  @override
  String toString() => 'Pause(${length.inMilliseconds} ms)';
}

/// How long each kind of pause is. The voice itself already breathes a little after every sentence.
abstract final class NotesPauses {
  static const sentence = Duration(milliseconds: 250);
  static const item = Duration(milliseconds: 500);
  static const paragraph = Duration(milliseconds: 800);
  static const beforeTitle = Duration(milliseconds: 900);
  static const afterTitle = Duration(milliseconds: 800);
  static const section = Duration(milliseconds: 1800);
  static const repeatGap = Duration(milliseconds: 900);

  /// [repeat N]: at most this many times.
  static const mostRepeats = 5;
  static const mark = Duration(seconds: 1);
  static const longestMark = Duration(seconds: 10);
}

/// The speed factor for [slow] parts.
const double slowFactor = 0.82;

enum _Kind { text, title, item }

class _Block {
  _Block(this.kind, this.text, {this.afterSection = false});

  final _Kind kind;
  String text;
  final bool afterSection;
}

final RegExp _sectionLine = RegExp(r'^\s*(?:-{3,}|\*{3,}|_{3,}|={3,}|—{2,})\s*$');
final RegExp _titleLine = RegExp(r'^\s*#{1,6}\s+(.*)$');
final RegExp _bulletLine = RegExp(r'^\s*(?:[-*•●▪◦‣–]|(\d{1,3})[.)]|([a-z])\))\s+(.*)$');
final RegExp _sentenceEnd = RegExp(r'''[.!?:;…]["'”’)\]]*$''');
final RegExp _mark = RegExp(
  r'\[\s*(pause(?:\s+(\d+(?:\.\d+)?)\s*s?)?|/?slow|/repeat|repeat(?:\s+(\d+)\s*(?:x|times)?)?)\s*\]',
  caseSensitive: false,
);

/// Cleans text that came out of a PDF: joins words broken over two lines, removes markdown stars.
String _clean(String text) => text
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .replaceAll(RegExp('[\u200B-\u200D\uFEFF\u00AD]'), '')
    .replaceAll('\t', ' ')
    .replaceAll('\u00A0', ' ');

String _tidy(String text) => text
    .replaceAll(RegExp(r'\[\s*\?\s*\]'), '') // "[?]" = the AI wasn't sure; never read out
    .replaceAll(RegExp(r'\*\*|__|`|(?<!\w)\*(?=\S)|(?<=\S)\*(?!\w)'), '')
    .replaceAllMapped(RegExp(r'\[([^\[\]]*)\]'), (m) => m[1]!) // [inserted words] in quotes: read, no brackets
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAllMapped(RegExp(r'\s+([.,!?;:])'), (m) => m[1]!)
    .trim();

/// The notes as blocks: titles, list items and paragraphs, with section breaks.
List<_Block> _blocks(String text) {
  final lines = _clean(text).split('\n');
  final longest = lines.fold<int>(0, (m, l) => l.trim().length > m ? l.trim().length : m);
  final blocks = <_Block>[];
  _Block? open; // the paragraph or list item that a following line may continue
  var section = false;
  var previousLength = 0;

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty) {
      open = null;
      continue;
    }
    if (_sectionLine.hasMatch(line)) {
      open = null;
      section = true;
      continue;
    }
    final title = _titleLine.firstMatch(line);
    if (title != null) {
      blocks.add(_Block(_Kind.title, title[1]!, afterSection: section));
      section = false;
      open = null;
      continue;
    }
    final bullet = _bulletLine.firstMatch(line);
    if (bullet != null) {
      final number = bullet[1];
      final words = bullet[3]!;
      open = _Block(_Kind.item, number == null ? words : '$number. $words', afterSection: section);
      blocks.add(open);
      section = false;
      previousLength = line.length;
      continue;
    }
    final current = open;
    if (current != null) {
      // A short line that ended a sentence closes its paragraph (PDFs often have no empty lines).
      final ended = _sentenceEnd.hasMatch(current.text) && previousLength < longest * 0.7 && longest > 40;
      if (!ended) {
        if (RegExp(r'[A-Za-z]-$').hasMatch(current.text) && RegExp('^[a-z]').hasMatch(line)) {
          current.text = current.text.substring(0, current.text.length - 1) + line; // "every-\nthing"
        } else {
          current.text = '${current.text} $line';
        }
        previousLength = line.length;
        continue;
      }
    }
    open = _Block(_Kind.text, line, afterSection: section);
    blocks.add(open);
    section = false;
    previousLength = line.length;
  }
  if (section && blocks.isNotEmpty) blocks.add(_Block(_Kind.text, '', afterSection: true));
  return blocks;
}

/// The notes as words and pauses, in order. Never starts or ends with a pause; pauses next to each other become
/// the longest of them.
List<ScriptPart> parseNotes(String text) {
  final out = <ScriptPart>[];
  var slow = false;
  List<ScriptPart>? repeating;
  var times = 2;

  void add(ScriptPart part) => (repeating ?? out).add(part);
  void pause(Duration length) => add(PausePart(length));

  void say(String words, {bool heading = false}) {
    final clean = _tidy(words);
    if (clean.isEmpty) return;
    if (heading && !_sentenceEnd.hasMatch(clean)) {
      add(SpeakPart('$clean.', slow: slow, heading: true));
    } else {
      add(SpeakPart(clean, slow: slow, heading: heading));
    }
  }

  void endRepeat() {
    final parts = repeating;
    if (parts == null) return;
    repeating = null;
    for (var i = 0; i < times; i++) {
      if (i > 0) out.add(const PausePart(NotesPauses.repeatGap));
      out.addAll(parts);
    }
  }

  /// Says [text], obeying the marks in it.
  void sayWithMarks(String text, {bool heading = false}) {
    var from = 0;
    for (final m in _mark.allMatches(text)) {
      say(text.substring(from, m.start), heading: heading);
      from = m.end;
      final word = m[1]!.toLowerCase().replaceAll(RegExp(r'\s.*'), '');
      switch (word) {
        case 'pause':
          final seconds = double.tryParse(m[2] ?? '') ?? 1;
          final length = Duration(milliseconds: (seconds * 1000).round());
          pause(length > NotesPauses.longestMark ? NotesPauses.longestMark : length);
        case 'slow':
          slow = true;
        case '/slow':
          slow = false;
        case 'repeat':
          endRepeat();
          times = (int.tryParse(m[3] ?? '') ?? 2).clamp(1, NotesPauses.mostRepeats);
          repeating = [];
        case '/repeat':
          endRepeat();
      }
    }
    say(text.substring(from), heading: heading);
  }

  var first = true;
  _Kind? before;
  for (final block in _blocks(text)) {
    if (!first && block.afterSection) pause(NotesPauses.section);
    switch (block.kind) {
      case _Kind.title:
        if (!first) pause(NotesPauses.beforeTitle);
        sayWithMarks(block.text, heading: true);
        pause(NotesPauses.afterTitle);
      case _Kind.item:
        if (!first) pause(before == _Kind.item ? NotesPauses.item : NotesPauses.paragraph);
        final words = block.text.trim();
        sayWithMarks(_sentenceEnd.hasMatch(words) ? words : '$words.');
      case _Kind.text:
        if (!first) pause(NotesPauses.paragraph);
        sayWithMarks(block.text);
    }
    first = false;
    before = block.kind;
  }
  endRepeat();
  return _joinPauses(out);
}

List<ScriptPart> _joinPauses(List<ScriptPart> parts) {
  final out = <ScriptPart>[];
  for (final part in parts) {
    if (part is PausePart) {
      if (out.isEmpty) continue;
      final last = out.last;
      if (last is PausePart) {
        if (part.length > last.length) out[out.length - 1] = part;
        continue;
      }
    }
    out.add(part);
  }
  while (out.isNotEmpty && out.last is PausePart) {
    out.removeLast();
  }
  return out;
}

/// About how long the audio will be: Michael at speed 1.0 says about 165 words a minute.
Duration estimateLength(List<ScriptPart> parts, {double speed = 0.9}) {
  var ms = 0.0;
  for (final part in parts) {
    switch (part) {
      case PausePart(:final length):
        ms += length.inMilliseconds;
      case SpeakPart(:final text, slow: final isSlow):
        final words = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
        final sentences = RegExp(r'[.!?]').allMatches(text).length;
        ms +=
            words / (165 * speed * (isSlow ? slowFactor : 1)) * 60000 + sentences * NotesPauses.sentence.inMilliseconds;
    }
  }
  return Duration(milliseconds: ms.round());
}

/// Notes are made as parts of about this length: Part 1, Part 2 … (phone test round 4: 30 minutes of notes).
const Duration partLength = Duration(minutes: 5);

/// Splits long notes into parts of about [target], only at a real break: a new section or title is best, else between
/// paragraphs or list items. Text with no such break in time (one long block, or a PDF with no empty lines) is cut
/// between sentences, and text with no full stops at all between groups of words. Notes up to a minute longer than
/// [target] stay one part; a short last bit (under 90 s) joins the part before it. The pause at a cut is dropped (each
/// part starts at once). Nothing is lost or said twice.
List<List<ScriptPart>> splitIntoParts(List<ScriptPart> parts, {Duration target = partLength, double speed = 0.9}) {
  if (estimateLength(parts, speed: speed) <= target + const Duration(minutes: 1)) return [parts];
  final aim = target.inMilliseconds;

  // Long blocks are cut into sentences (or groups of words) so a part can end inside them; [group] remembers which
  // pieces came from one block, so they are joined again inside a part and said exactly as before.
  final pieces = <(ScriptPart, int)>[];
  var group = 0;
  for (final part in parts) {
    if (part is SpeakPart && estimateLength([part], speed: speed).inMilliseconds > 45000) {
      group++;
      for (final text in _sentenceChunks(part.text)) {
        pieces.add((SpeakPart(text, slow: part.slow, heading: part.heading), group));
      }
    } else {
      pieces.add((part, 0));
    }
  }

  final out = <List<(ScriptPart, int)>>[];
  var current = <(ScriptPart, int)>[];
  var ms = 0;
  for (final (part, from) in pieces) {
    if (current.isNotEmpty) {
      var cut = false;
      if (part is PausePart) {
        final big = part.length >= NotesPauses.beforeTitle; // a new section or a title comes
        cut =
            (big && ms >= aim * 0.8) ||
            (part.length >= NotesPauses.item && ms >= aim) ||
            (ms >= aim * 1.15); // a long stretch: any pause will do
      } else if (from != 0 && current.last.$2 == from) {
        cut = ms >= aim * 1.25; // no break came in time: between two sentences of one block
      }
      if (cut) {
        out.add(current);
        current = [];
        ms = 0;
        if (part is PausePart) continue;
      }
    }
    if (part is PausePart && current.isEmpty) continue;
    current.add((part, from));
    ms += estimateLength([part], speed: speed).inMilliseconds;
  }
  if (current.isNotEmpty) {
    if (out.isNotEmpty && ms < 90000) {
      out.last.addAll([(const PausePart(NotesPauses.paragraph), 0), ...current]);
    } else {
      out.add(current);
    }
  }
  return [for (final piece in out) _joinGroups(piece)];
}

/// Puts the sentences of one block back together (same text, same voice) inside a part.
List<ScriptPart> _joinGroups(List<(ScriptPart, int)> piece) {
  final joined = <ScriptPart>[];
  var lastGroup = 0;
  for (final (part, from) in piece) {
    final last = joined.isEmpty ? null : joined.last;
    if (from != 0 && from == lastGroup && part is SpeakPart && last is SpeakPart) {
      joined[joined.length - 1] = SpeakPart('${last.text} ${part.text}', slow: last.slow, heading: last.heading);
    } else {
      joined.add(part);
    }
    lastGroup = from;
  }
  return joined;
}

/// A long block as sentences; a sentence of more than 60 words (or text with no full stops) as groups of 40 words.
List<String> _sentenceChunks(String text) {
  final out = <String>[];
  for (final sentence in text.split(RegExp(r'(?<=[.!?…])\s+'))) {
    final words = sentence.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) continue;
    if (words.length <= 60) {
      out.add(words.join(' '));
      continue;
    }
    for (var k = 0; k < words.length; k += 40) {
      out.add(words.sublist(k, (k + 40).clamp(0, words.length)).join(' '));
    }
  }
  return out;
}

/// How many words there are to say (to show the person, and to refuse an empty text).
int wordCount(List<ScriptPart> parts) =>
    parts.whereType<SpeakPart>().fold(0, (n, p) => n + p.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length);
