import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/notes/logic/notes_script.dart';
import 'package:micbol_player/features/notes/logic/pronouncer.dart';
import 'package:micbol_player/features/notes/logic/spoken_text.dart';

/// A tiny word list in the voice's format.
final _lexicon = Lexicon.parse('''
faith f ˈ A θ
comes k ˈ ʌ m z
come k ˈ ʌ m
become b ə k ˈ ʌ m
bless b l ˈ ɛ s
run ɹ ˈ ʌ n
make m ˈ A k
carry k ˈ æ ɹ i
kind k ˈ I n d
god ɡ ˈ ɑ d
hope h ˈ O p
want w ˈ ɑ n t
watch w ˈ ɑ ʧ
book b ˈ ʊ k
prayer p ɹ ˈ ɛ ɹ
warrior w ˈ ɔ ɹ i ə ɹ
the ð i
a A
i I
lord l ˈ ɔ ɹ d
''');

void main() {
  group('numbers in words', () {
    test('whole numbers the Nigerian way', () {
      expect(numberWords(0), 'zero');
      expect(numberWords(16), 'sixteen');
      expect(numberWords(42), 'forty-two');
      expect(numberWords(105), 'one hundred and five');
      expect(numberWords(5000), 'five thousand');
      expect(numberWords(2500000), 'two million, five hundred thousand');
      expect(numberWords(1001), 'one thousand and one');
    });

    test('ordinals and years', () {
      expect(ordinalWords(1), 'first');
      expect(ordinalWords(23), 'twenty-third');
      expect(ordinalWords(12), 'twelfth');
      expect(ordinalWords(40), 'fortieth');
      expect(ordinalWords(100), 'one hundredth');
      expect(yearWords(2026), 'twenty twenty-six');
      expect(yearWords(2005), 'two thousand and five');
      expect(yearWords(1999), 'nineteen ninety-nine');
      expect(yearWords(1900), 'nineteen hundred');
      expect(yearWords(1905), 'nineteen oh five');
    });
  });

  group('spoken text', () {
    test('Bible references', () {
      expect(spokenText('Read John 3:16 today.'), 'Read John chapter three, verse sixteen today.');
      expect(spokenText('1 Cor 13:4-7'), 'First Corinthians chapter thirteen, verses four to seven');
      expect(spokenText('Rom. 8:28'), 'Romans chapter eight, verse twenty-eight');
      expect(spokenText('Ps 23:1, 4'), 'Psalm chapter twenty-three, verses one and four');
      expect(spokenText('2 Kings 5'), 'Second Kings five');
      expect(spokenText('Psalm 23'), 'Psalm twenty-three');
    });

    test('dates, times, money, percent and ranges', () {
      expect(spokenText('on 23/12/2026'), 'on the twenty-third of December, twenty twenty-six');
      expect(spokenText('at 10:30am'), 'at ten thirty a m');
      expect(spokenText('at 7:05 pm.'), 'at seven oh five p m.');
      expect(spokenText('gave ₦5,000 to'), 'gave five thousand naira to');
      expect(spokenText('₦5,000'), 'five thousand naira');
      expect(spokenText(r'$2.5m'), 'two point five million dollars');
      expect(spokenText('50%'), 'fifty percent');
      expect(spokenText('chapters 3-5'), 'chapters three to five');
      expect(spokenText('the 3rd day'), 'the third day');
      expect(spokenText('in 1960'), 'in nineteen sixty');
      expect(spokenText('1,250 people'), 'one thousand, two hundred and fifty people');
    });

    test('short forms and signs', () {
      expect(spokenText('e.g. love'), 'for example love');
      expect(spokenText('faith, hope etc.'), 'faith, hope et cetera');
      expect(spokenText('Dr. Ade and Pst. Bayo'), 'Doctor Ade and Pastor Bayo');
      expect(spokenText('see v. 3'), 'see verse three');
      expect(spokenText('salt & light'), 'salt and light');
      expect(spokenText('and/or'), 'and or or');
    });
  });

  group('notes and pauses', () {
    test('paragraphs, titles, lists and sections', () {
      final parts = parseNotes('''
# Faith

Faith comes by hearing.
Hearing by the word.

- Pray daily
- Read

---
New part.''');
      expect(parts, [
        const SpeakPart('Faith.', heading: true),
        const PausePart(NotesPauses.afterTitle),
        const SpeakPart('Faith comes by hearing. Hearing by the word.'),
        const PausePart(NotesPauses.paragraph),
        const SpeakPart('Pray daily.'),
        const PausePart(NotesPauses.item),
        const SpeakPart('Read.'),
        const PausePart(NotesPauses.section),
        const SpeakPart('New part.'),
      ]);
    });

    test('marks: pause, slow, repeat; [?] and brackets are not read', () {
      final parts = parseNotes(
        'Listen [pause 3] now. [slow]Be still[/slow] and know. [repeat]God is love.[/repeat] He [was] there [?].',
      );
      expect(parts, [
        const SpeakPart('Listen'),
        const PausePart(Duration(seconds: 3)),
        const SpeakPart('now.'),
        const SpeakPart('Be still', slow: true),
        const SpeakPart('and know.'),
        const SpeakPart('God is love.'),
        const PausePart(NotesPauses.repeatGap),
        const SpeakPart('God is love.'),
        const SpeakPart('He was there.'),
      ]);
    });

    test('[repeat 3] says it 3 times, at most 5; "x2" style works too', () {
      final three = parseNotes('[repeat 3]I am more than a conqueror.[/repeat]');
      expect(three.whereType<SpeakPart>().length, 3);
      expect(three.whereType<PausePart>().length, 2);
      expect(parseNotes('[repeat 9]Grace.[/repeat]').whereType<SpeakPart>().length, NotesPauses.mostRepeats);
      expect(parseNotes('[Repeat 2x]Grace.[/repeat]').whereType<SpeakPart>().length, 2);
      expect(parseNotes('[repeat]Grace.[/repeat] Then.').whereType<SpeakPart>().length, 3);
    });

    test('a pause mark is never longer than 10 seconds; no pause at the start or end', () {
      final parts = parseNotes('[pause]Hello[pause 60]there[pause]');
      expect(parts, [const SpeakPart('Hello'), const PausePart(NotesPauses.longestMark), const SpeakPart('there')]);
    });

    test('lines broken by a PDF are joined; a short line that ends a sentence ends its paragraph', () {
      final parts = parseNotes(
        'When you read, write down what speaks to you and come back to it again and\n'
        'again until it becomes part of you, every-\n'
        'thing you learnt.\n'
        'Next thought here, a new paragraph.',
      );
      expect(
        parts.first,
        const SpeakPart(
          'When you read, write down what speaks to you and come back to it again and again until it becomes part of '
          'you, everything you learnt.',
        ),
      );
      expect(parts[1], const PausePart(NotesPauses.paragraph));
    });

    test('length estimate and word count', () {
      final parts = parseNotes(List.filled(165, 'word').join(' '));
      expect(wordCount(parts), 165);
      final length = estimateLength(parts, speed: 1);
      expect(length.inSeconds, inInclusiveRange(59, 61));
    });
  });

  group('pronouncer', () {
    final p = Pronouncer(_lexicon);

    test('known words, endings and short forms', () {
      expect(p.word('faith'), 'fˈAθ');
      expect(p.word('Faith'), 'fˈAθ');
      expect(p.word('becomes'), 'bəkˈʌmz');
      expect(p.word('blessed'), 'blˈɛst');
      expect(p.word('wanted'), 'wˈɑntɪd');
      expect(p.word('hoped'), 'hˈOpt');
      expect(p.word('running'), 'ɹˈʌnɪŋ');
      expect(p.word('making'), 'mˈAkɪŋ');
      expect(p.word('carried'), 'kˈæɹid');
      expect(p.word('watches'), 'wˈɑʧɪz');
      expect(p.word("God's"), 'ɡˈɑdz');
      expect(p.word('books'), 'bˈʊks');
      expect(p.word('kindly'), 'kˈIndli');
      expect(p.word('prayerwarrior'), 'pɹˈɛɹwˈɔɹiəɹ');
      expect(p.word('KJV'), 'kˈA ʤˈA vˈi');
      expect(p.word('LORD'), 'lˈɔɹd');
    });

    test('names from spelling', () {
      expect(p.word('Bolaji'), 'bOlˈɑʤi');
      expect(p.word('Tunde'), 'tˈundA');
      expect(p.word('Adebayo'), 'ɑdɛbˈɑjO');
      expect(p.word('Ṣọlá'), 'ʃˈɔlɑ');
    });

    test('a sentence keeps its punctuation; unknown symbols are dropped', () {
      expect(p.sentence('Faith comes, the Lord.'), 'fˈAθ kˈʌmz, ði lˈɔɹd.');
      expect(p.sentence('the kind-god'), 'ði kˈInd ɡˈɑd', reason: 'no pause inside twenty-third');
      final strict = Pronouncer(_lexicon, symbols: {'f', 'A', 'θ', '.'});
      expect(strict.sentence('faith.'), 'fAθ.');
    });

    test('sentences are split, and long ones cut at a comma', () {
      expect(splitSentences('One. Two! Three?'), ['One.', 'Two!', 'Three?']);
      final long = '${List.filled(40, 'word').join(' ')}, ${List.filled(40, 'more').join(' ')}.';
      final parts = splitSentences(long, longest: 250);
      expect(parts.length, 2);
      expect(parts.first.endsWith(','), isTrue);
    });
  });

  group('long notes become parts (round 4)', () {
    const sentence = 'Faith is the substance of things hoped for and the evidence of things not seen today';
    String words(List<ScriptPart> parts) =>
        parts.whereType<SpeakPart>().map((p) => p.text).join(' ').split(RegExp(r'\s+')).join(' ');

    void checkParts(String name, String text, {required int atLeast}) {
      final all = parseNotes(text);
      final pieces = splitIntoParts(all);
      expect(pieces.length, greaterThanOrEqualTo(atLeast), reason: '$name: number of parts');
      expect(words(pieces.expand((p) => p).toList()), words(all), reason: '$name: no word lost, doubled or moved');
      for (final (i, piece) in pieces.indexed) {
        expect(piece, isNotEmpty, reason: '$name part ${i + 1} empty');
        expect(piece.first, isA<SpeakPart>(), reason: '$name part ${i + 1} starts with a pause');
        final length = estimateLength(piece);
        expect(length, lessThan(const Duration(minutes: 7, seconds: 30)), reason: '$name part ${i + 1}: $length');
        if (i < pieces.length - 1) {
          expect(length, greaterThan(const Duration(minutes: 3)), reason: '$name part ${i + 1} too short: $length');
        }
      }
    }

    test('short notes stay one part', () {
      final all = parseNotes(List.filled(40, '$sentence.').join('\n\n'));
      expect(estimateLength(all), lessThan(const Duration(minutes: 6)));
      expect(splitIntoParts(all), [all]);
    });

    test('30 minutes with titles and paragraphs: cut at the titles', () {
      final text = [
        for (var t = 1; t <= 6; t++) ...[
          '# Point $t',
          for (var p = 0; p < 5; p++) List.filled(10, '$sentence.').join(' '),
        ],
      ].join('\n\n');
      final pieces = splitIntoParts(parseNotes(text));
      checkParts('titles', text, atLeast: 5);
      for (final piece in pieces) {
        final first = piece.first as SpeakPart;
        expect(first.heading, isTrue, reason: 'each part starts at a title: "${first.text}"');
      }
    });

    test('a PDF with one sentence per line and no empty lines is still cut', () {
      checkParts('lines', List.filled(300, '$sentence.').join('\n'), atLeast: 5);
    });

    test('one huge paragraph is cut between sentences', () {
      final text = List.filled(300, '$sentence.').join(' ');
      checkParts('paragraph', text, atLeast: 5);
      for (final piece in splitIntoParts(parseNotes(text))) {
        final last = piece.whereType<SpeakPart>().last.text;
        expect(last.endsWith('.'), isTrue, reason: 'a part ends at the end of a sentence');
      }
    });

    test('text with no full stops at all is cut between groups of words', () {
      checkParts('no stops', List.filled(300, sentence).join(' '), atLeast: 5);
    });

    test('lists, slow parts and repeats keep their marks in the parts', () {
      final text = [
        for (var t = 1; t <= 4; t++) ...[
          '# Point $t',
          for (var i = 0; i < 8; i++) '- ${List.filled(3, '$sentence.').join(' ')}',
          '[slow]${List.filled(6, '$sentence.').join(' ')}[/slow]',
          '[repeat 2]I am more than a conqueror.[/repeat]',
        ],
      ].join('\n');
      checkParts('mixed', text, atLeast: 2);
      final pieces = splitIntoParts(parseNotes(text));
      expect(pieces.expand((p) => p).whereType<SpeakPart>().where((p) => p.slow), isNotEmpty);
    });

    test('a short end joins the part before it', () {
      final text = List.filled(85, '$sentence.').join('\n\n'); // a bit over 6 minutes
      final pieces = splitIntoParts(parseNotes(text));
      expect(estimateLength(pieces.last), greaterThan(const Duration(seconds: 90)));
    });
  });
}
