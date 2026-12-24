/// Turns English words into the sounds the Kokoro voice reads (D-37).
///
/// The voice engine (sherpa-onnx 2) skips every word it doesn't know, so the app works the sounds out itself:
///  1. the word list that comes with the voice (174,000 words),
///  2. words the list misses but the app needs (some Bible books),
///  3. word endings: "becomes" = "become" + s, "blessed", "running", "kindly", "God's" …,
///  4. short forms in capitals spelled out ("KJV" → K J V),
///  5. simple spelling rules for anything else, tuned for Nigerian names ("Bolaji", "Olorunwo", "Tunde").
/// The result is one string per sentence, in the symbols of the voice's tokens.txt. Pure Dart (no Flutter).
library;

/// The word list: one word per line, then its sounds separated by spaces ("faith f ˈ A θ").
class Lexicon {
  Lexicon(Map<String, String> words) : _words = words;

  factory Lexicon.parse(String text) {
    final words = <String, String>{};
    var start = 0;
    while (start < text.length) {
      var end = text.indexOf('\n', start);
      if (end < 0) end = text.length;
      final space = text.indexOf(' ', start);
      if (space > start && space < end) {
        final word = text.substring(start, space);
        if (!words.containsKey(word)) {
          words[word] = text.substring(space + 1, end).replaceAll(' ', '').replaceAll('\r', '');
        }
      }
      start = end + 1;
    }
    return Lexicon(words);
  }

  final Map<String, String> _words;

  String? operator [](String word) => _words[word] ?? _extra[word];

  int get length => _words.length;
}

/// Words the voice's list doesn't have.
const Map<String, String> _extra = {
  'matthew': 'mˈæθju',
  'luke': 'lˈuk',
  'jude': 'ʤˈud',
  'ephesians': 'ɪfˈiʒənz',
  'philippians': 'fɪlˈɪpiənz',
  'colossians': 'kəlˈɑʃənz',
  'thessalonians': 'θˌɛsəlˈOniənz',
  'galatians': 'ɡəlˈAʃənz',
  'micbol': 'mˈɪkbɑl',
};

const Map<String, String> _letterNames = {
  'a': 'ˈA', 'b': 'bˈi', 'c': 'sˈi', 'd': 'dˈi', 'e': 'ˈi', 'f': 'ˈɛf', 'g': 'ʤˈi', 'h': 'ˈAʧ', 'i': 'ˈI', //
  'j': 'ʤˈA', 'k': 'kˈA', 'l': 'ˈɛl', 'm': 'ˈɛm', 'n': 'ˈɛn', 'o': 'ˈO', 'p': 'pˈi', 'q': 'kjˈu', 'r': 'ˈɑɹ',
  's': 'ˈɛs', 't': 'tˈi', 'u': 'jˈu', 'v': 'vˈi', 'w': 'dˈʌbᵊlju', 'x': 'ˈɛks', 'y': 'wˈI', 'z': 'zˈɛd',
};

/// Letters with tone marks or dots (Yoruba, French …) → plain letters the rules know. ẹ, ọ and ṣ keep their sound.
const Map<String, String> _plainLetters = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'å': 'a', //
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'ẹ': 'ɛ', 'ẹ́': 'ɛ', 'ẹ̀': 'ɛ',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o', 'ọ': 'ɔ', 'ọ́': 'ɔ', 'ọ̀': 'ɔ',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ṣ': 'ʃ', 'ñ': 'n', 'ń': 'n', 'ǹ': 'n', 'ç': 's',
};

const _vowelSounds = 'aeiouyAIOWYɑɐɒæɔəɚɛɜɪʊʌᵊɨɔ';
const _hissing = {'s', 'z', 'ʃ', 'ʒ', 'ʧ', 'ʤ'};
const _voiceless = {'p', 't', 'k', 'f', 'θ'};
const _voicelessForEd = {'p', 'k', 'f', 'θ', 'ʃ', 's', 'ʧ'};

/// The last real sound of [phones] (stress and length marks skipped).
String _lastSound(String phones) {
  for (var i = phones.length - 1; i >= 0; i--) {
    final c = phones[i];
    if (c != 'ˈ' && c != 'ˌ' && c != 'ː') return c;
  }
  return '';
}

String _addS(String stem) {
  final last = _lastSound(stem);
  if (_hissing.contains(last)) return '$stemɪz';
  if (_voiceless.contains(last)) return '${stem}s';
  return '${stem}z';
}

String _addEd(String stem) {
  final last = _lastSound(stem);
  if (last == 't' || last == 'd') return '$stemɪd';
  if (_voicelessForEd.contains(last)) return '${stem}t';
  return '${stem}d';
}

class Pronouncer {
  Pronouncer(this.lexicon, {this.symbols});

  final Lexicon lexicon;

  /// The symbols the voice knows (from tokens.txt); anything else is left out. Null = keep everything (tests).
  final Set<String>? symbols;

  static final RegExp _token = RegExp(
    r"[A-Za-zÀ-ÿĀ-žḀ-ỿ\u0300-\u036F]+(?:['’-][A-Za-zÀ-ÿĀ-žḀ-ỿ\u0300-\u036F]+)*|[.,!?;:…—()“”\x22-]",
  );

  /// The sounds of one sentence (already in words: see spokenText). Punctuation is kept for the voice's rhythm.
  String sentence(String text) {
    final out = StringBuffer();
    var openQuote = false;
    var pendingOpen = '';
    for (final m in _token.allMatches(text)) {
      final t = m[0]!;
      if (t.length == 1 && '.,!?;:…—()“”"-'.contains(t)) {
        var mark = t;
        if (t == '"') {
          mark = openQuote ? '”' : '“';
          openQuote = !openQuote;
        }
        if (t == '-') mark = ',';
        if (mark == '(' || mark == '“') {
          pendingOpen += mark;
        } else if (out.isNotEmpty) {
          out.write(mark);
        }
        continue;
      }
      final sounds = word(t);
      if (sounds.isEmpty) continue;
      if (out.isNotEmpty) out.write(' ');
      out
        ..write(pendingOpen)
        ..write(sounds);
      pendingOpen = '';
    }
    return _keepKnown(out.toString());
  }

  String _keepKnown(String phones) {
    final symbols = this.symbols;
    if (symbols == null) return phones;
    final b = StringBuffer();
    for (final rune in phones.runes) {
      final c = String.fromCharCode(rune);
      if (symbols.contains(c)) b.write(c);
    }
    return b.toString();
  }

  /// The sounds of one word.
  String word(String raw) {
    final w = raw.replaceAll('’', "'");
    final lower = w.toLowerCase();
    final known = lexicon[lower];
    if (known != null) return known;

    // Capitals of 2–5 letters that aren't a word: say the letters ("KJV", "NIV", "RCCG").
    if (w.length >= 2 && w.length <= 5 && w == w.toUpperCase() && RegExp(r'^[A-Z]+$').hasMatch(w)) {
      return [for (final c in lower.split('')) _letterNames[c]!].join(' ');
    }
    if (lower.length == 1 && _letterNames.containsKey(lower)) return _letterNames[lower]!;

    if (w.contains('-')) {
      return [for (final part in w.split('-')) if (part.isNotEmpty) word(part)].join(' ');
    }
    return _byEnding(lower, 0) ?? _byParts(lower) ?? spell(lower);
  }

  String? _known(String w, int depth) => lexicon[w] ?? (depth < 1 ? _byEnding(w, depth + 1) : null);

  /// "becomes", "blessed", "running", "carried", "kindly", "God's" …: a known word with an ending.
  String? _byEnding(String w, int depth) {
    String? stem(String base) {
      if (base.length < 2) return null;
      return _known(base, depth) ??
          _known('${base}e', depth) ??
          (base.length > 2 && base[base.length - 1] == base[base.length - 2]
              ? _known(base.substring(0, base.length - 1), depth)
              : null);
    }

    if (w.endsWith("'s")) {
      final s = _known(w.substring(0, w.length - 2), depth);
      if (s != null) return _addS(s);
    }
    if (w.endsWith("s'")) {
      final s = _known(w.substring(0, w.length - 1), depth);
      if (s != null) return s;
    }
    if (w.endsWith('ies') && w.length > 4) {
      final s = _known('${w.substring(0, w.length - 3)}y', depth);
      if (s != null) return '${s}z';
    }
    if (w.endsWith('es') && w.length > 3) {
      final s = _known(w.substring(0, w.length - 2), depth);
      if (s != null) return _addS(s);
    }
    if (w.endsWith('s') && !w.endsWith('ss') && w.length > 3) {
      final s = _known(w.substring(0, w.length - 1), depth);
      if (s != null) return _addS(s);
    }
    if (w.endsWith('ied') && w.length > 4) {
      final s = _known('${w.substring(0, w.length - 3)}y', depth);
      if (s != null) return '${s}d';
    }
    if (w.endsWith('ed') && w.length > 4) {
      final s = stem(w.substring(0, w.length - 2));
      if (s != null) return _addEd(s);
    }
    if (w.endsWith('ing') && w.length > 4) {
      final s = stem(w.substring(0, w.length - 3));
      if (s != null) return '$sɪŋ';
    }
    for (final (ending, sounds) in const [
      ('ly', 'li'),
      ('ness', 'nəs'),
      ('ment', 'mənt'),
      ('ful', 'fəl'),
      ('less', 'ləs'),
      ('er', 'əɹ'),
      ('est', 'ɪst'),
      ('able', 'əbᵊl'),
    ]) {
      if (w.endsWith(ending) && w.length > ending.length + 2) {
        final base = w.substring(0, w.length - ending.length);
        final s = stem(base) ?? (base.endsWith('i') ? _known('${base.substring(0, base.length - 1)}y', depth) : null);
        if (s != null) return '$s$sounds';
      }
    }
    return null;
  }

  /// Two known words written together ("prayerwarrior"), or a known word after un-, re-, dis- … .
  String? _byParts(String w) {
    for (final (prefix, sounds) in const [
      ('un', 'ʌn'),
      ('re', 'ɹi'),
      ('dis', 'dɪs'),
      ('mis', 'mɪs'),
      ('pre', 'pɹi'),
      ('over', 'ˌOvəɹ'),
      ('under', 'ˌʌndəɹ'),
      ('out', 'ˌWt'),
      ('self', 'sˌɛlf'),
    ]) {
      if (w.startsWith(prefix) && w.length > prefix.length + 3) {
        final rest = lexicon[w.substring(prefix.length)] ?? _byEnding(w.substring(prefix.length), 1);
        if (rest != null) return '$sounds$rest';
      }
    }
    for (var cut = w.length - 3; cut >= 3; cut--) {
      final a = lexicon[w.substring(0, cut)];
      if (a == null) continue;
      final b = lexicon[w.substring(cut)] ?? _byEnding(w.substring(cut), 1);
      if (b != null) return '$a$b';
    }
    return null;
  }

  /// Sounds from spelling alone, for names and words no list knows. Each vowel is said (as in Yoruba, Igbo and Hausa
  /// names); the stress goes on the second-last syllable when there are three or more.
  String spell(String word) {
    var w = word.toLowerCase();
    for (final e in _plainLetters.entries) {
      w = w.replaceAll(e.key, e.value);
    }
    w = w.replaceAll(RegExp(r'[^a-zɛɔʃ]'), '');
    if (w.isEmpty) return '';

    final out = <(String, bool)>[]; // (sounds, is a vowel)
    var i = 0;
    bool isVowel(int at) => at < w.length && 'aeiouɛɔ'.contains(w[at]);
    while (i < w.length) {
      final rest = w.substring(i);
      final next = i + 1 < w.length ? w[i + 1] : '';
      (String, int, bool)? pick() {
        for (final (letters, sounds, vowel) in const [
          ('tch', 'ʧ', false),
          ('sch', 'sk', false),
          ('ch', 'ʧ', false),
          ('sh', 'ʃ', false),
          ('th', 'θ', false),
          ('ph', 'f', false),
          ('gh', 'ɡ', false),
          ('gb', 'ɡb', false),
          ('kp', 'kp', false),
          ('ck', 'k', false),
          ('qu', 'kw', false),
          ('ng', 'ŋ', false),
          ('ee', 'i', true),
          ('oo', 'u', true),
          ('ou', 'u', true),
          ('ai', 'I', true),
          ('ei', 'A', true),
          ('oa', 'O', true),
          ('au', 'ɔ', true),
          ('ie', 'i', true),
        ]) {
          if (rest.startsWith(letters)) return (sounds, letters.length, vowel);
        }
        return null;
      }

      final two = pick();
      if (two != null) {
        out.add((two.$1, two.$3));
        i += two.$2;
        continue;
      }
      final c = w[i];
      if (i + 1 < w.length && next == c && !'aeiouɛɔ'.contains(c)) {
        i++; // double consonant = one sound
        continue;
      }
      final sound = switch (c) {
        'a' => ('ɑ', true),
        'e' => (i == w.length - 1 ? 'A' : 'ɛ', true),
        'i' => ('i', true),
        'o' => ('O', true),
        'u' => ('u', true),
        'ɛ' => ('ɛ', true),
        'ɔ' => ('ɔ', true),
        'y' => isVowel(i + 1) || i == 0 ? ('j', false) : ('i', true),
        'c' => ('eiy'.contains(next) && next.isNotEmpty ? 's' : 'k', false),
        'g' => ('ɡ', false),
        'j' => ('ʤ', false),
        'r' => ('ɹ', false),
        'x' => ('ks', false),
        'q' => ('k', false),
        _ => (c, false),
      };
      out.add(sound);
      i++;
    }

    final vowels = [for (var k = 0; k < out.length; k++) if (out[k].$2) k];
    final stressAt = vowels.isEmpty
        ? -1
        : vowels.length >= 3
        ? vowels[vowels.length - 2]
        : vowels.first;
    final b = StringBuffer();
    for (var k = 0; k < out.length; k++) {
      if (k == stressAt) b.write('ˈ');
      b.write(out[k].$1);
    }
    return b.toString();
  }

  /// Whether [c] is a vowel sound (used by tests).
  static bool isVowelSound(String c) => _vowelSounds.contains(c);
}

/// Splits spoken text into sentences the voice can say in one go (long ones are cut at a comma or a semicolon).
List<String> splitSentences(String text, {int longest = 280}) {
  final out = <String>[];
  final parts = text.split(RegExp(r'(?<=[.!?…]["”’)]?)\s+'));
  for (final raw in parts) {
    var s = raw.trim();
    if (s.isEmpty) continue;
    while (s.length > longest) {
      var cut = s.lastIndexOf(RegExp('[,;:—]'), longest);
      if (cut < longest ~/ 3) cut = s.lastIndexOf(' ', longest);
      if (cut <= 0) cut = longest;
      out.add(s.substring(0, cut + 1).trim());
      s = s.substring(cut + 1).trim();
    }
    if (s.isNotEmpty) out.add(s);
  }
  return out;
}
