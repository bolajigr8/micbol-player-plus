/// Turns written notes into words a voice can say (Notes to audio, D-37).
///
/// The voice only knows words, so numbers, dates, money, Bible references and short forms are written out first:
/// "John 3:16-18" → "John chapter three, verses sixteen to eighteen", "₦5,000" → "five thousand naira",
/// "23rd" → "twenty-third", "2026" → "twenty twenty-six", "e.g." → "for example".
/// Pure Dart (no Flutter), so it is tested fast.
library;

/// Full book names, keyed by the lower-case forms people write (with or without a full stop).
const Map<String, String> _bibleBooks = {
  'genesis': 'Genesis', 'gen': 'Genesis', 'gn': 'Genesis',
  'exodus': 'Exodus', 'exod': 'Exodus', 'ex': 'Exodus',
  'leviticus': 'Leviticus', 'lev': 'Leviticus',
  'numbers': 'Numbers', 'num': 'Numbers',
  'deuteronomy': 'Deuteronomy', 'deut': 'Deuteronomy', 'dt': 'Deuteronomy',
  'joshua': 'Joshua', 'josh': 'Joshua',
  'judges': 'Judges', 'judg': 'Judges',
  'ruth': 'Ruth',
  'samuel': 'Samuel', 'sam': 'Samuel',
  'kings': 'Kings', 'kgs': 'Kings',
  'chronicles': 'Chronicles', 'chron': 'Chronicles', 'chr': 'Chronicles',
  'ezra': 'Ezra',
  'nehemiah': 'Nehemiah', 'neh': 'Nehemiah',
  'esther': 'Esther', 'esth': 'Esther',
  'job': 'Job',
  'psalm': 'Psalm', 'psalms': 'Psalm', 'ps': 'Psalm', 'psa': 'Psalm',
  'proverbs': 'Proverbs', 'prov': 'Proverbs', 'pr': 'Proverbs',
  'ecclesiastes': 'Ecclesiastes', 'eccl': 'Ecclesiastes', 'eccles': 'Ecclesiastes', 'ecc': 'Ecclesiastes',
  'song': 'Song', 'isaiah': 'Isaiah', 'isa': 'Isaiah', 'is': 'Isaiah',
  'jeremiah': 'Jeremiah', 'jer': 'Jeremiah',
  'lamentations': 'Lamentations', 'lam': 'Lamentations',
  'ezekiel': 'Ezekiel', 'ezek': 'Ezekiel',
  'daniel': 'Daniel', 'dan': 'Daniel',
  'hosea': 'Hosea', 'hos': 'Hosea',
  'joel': 'Joel', 'amos': 'Amos', 'obadiah': 'Obadiah', 'obad': 'Obadiah',
  'jonah': 'Jonah', 'micah': 'Micah', 'mic': 'Micah', 'nahum': 'Nahum',
  'habakkuk': 'Habakkuk', 'hab': 'Habakkuk',
  'zephaniah': 'Zephaniah', 'zeph': 'Zephaniah',
  'haggai': 'Haggai', 'hag': 'Haggai',
  'zechariah': 'Zechariah', 'zech': 'Zechariah',
  'malachi': 'Malachi', 'mal': 'Malachi',
  'matthew': 'Matthew', 'matt': 'Matthew', 'mt': 'Matthew',
  'mark': 'Mark', 'mk': 'Mark',
  'luke': 'Luke', 'lk': 'Luke',
  'john': 'John', 'jn': 'John', 'jhn': 'John',
  'acts': 'Acts',
  'romans': 'Romans', 'rom': 'Romans',
  'corinthians': 'Corinthians', 'cor': 'Corinthians',
  'galatians': 'Galatians', 'gal': 'Galatians',
  'ephesians': 'Ephesians', 'eph': 'Ephesians',
  'philippians': 'Philippians', 'phil': 'Philippians', 'php': 'Philippians',
  'colossians': 'Colossians', 'col': 'Colossians',
  'thessalonians': 'Thessalonians', 'thess': 'Thessalonians', 'thes': 'Thessalonians',
  'timothy': 'Timothy', 'tim': 'Timothy',
  'titus': 'Titus', 'philemon': 'Philemon', 'phlm': 'Philemon',
  'hebrews': 'Hebrews', 'heb': 'Hebrews',
  'james': 'James', 'jas': 'James',
  'peter': 'Peter', 'pet': 'Peter',
  'jude': 'Jude',
  'revelation': 'Revelation', 'revelations': 'Revelation', 'rev': 'Revelation',
};

const _ones = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', //
  'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
];
const _tens = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// 105 → "one hundred and five", 2500000 → "two million, five hundred thousand" (the way it is said in Nigeria).
String numberWords(int n) {
  if (n < 0) return 'minus ${numberWords(-n)}';
  if (n < 20) return _ones[n];
  if (n < 100) return _tens[n ~/ 10] + (n % 10 == 0 ? '' : '-${_ones[n % 10]}');
  if (n < 1000) {
    final rest = n % 100;
    return '${_ones[n ~/ 100]} hundred${rest == 0 ? '' : ' and ${numberWords(rest)}'}';
  }
  for (final (size, name) in const [(1000000000000, 'trillion'), (1000000000, 'billion'), (1000000, 'million'), (1000, 'thousand')]) {
    if (n >= size) {
      final rest = n % size;
      final head = '${numberWords(n ~/ size)} $name';
      if (rest == 0) return head;
      return rest < 100 ? '$head and ${numberWords(rest)}' : '$head, ${numberWords(rest)}';
    }
  }
  return n.toString();
}

/// 1 → "first", 23 → "twenty-third", 100 → "one hundredth".
String ordinalWords(int n) {
  final words = numberWords(n);
  const special = {
    'one': 'first', 'two': 'second', 'three': 'third', 'five': 'fifth', 'eight': 'eighth', //
    'nine': 'ninth', 'twelve': 'twelfth',
  };
  final cut = words.lastIndexOf(RegExp('[ -]'));
  final head = cut < 0 ? '' : words.substring(0, cut + 1);
  final last = cut < 0 ? words : words.substring(cut + 1);
  if (special.containsKey(last)) return head + special[last]!;
  if (last.endsWith('y')) return '$head${last.substring(0, last.length - 1)}ieth';
  return '$head${last}th';
}

/// 1999 → "nineteen ninety-nine", 2005 → "two thousand and five", 2026 → "twenty twenty-six", 1900 → "nineteen hundred".
String yearWords(int year) {
  if (year >= 2000 && year < 2010) return numberWords(year);
  final high = year ~/ 100;
  final low = year % 100;
  if (low == 0) return '${numberWords(high)} hundred';
  if (low < 10) return '${numberWords(high)} oh ${numberWords(low)}';
  return '${numberWords(high)} ${numberWords(low)}';
}

String _digitsWords(String digits) => [for (final d in digits.split('')) _ones[int.parse(d)]].join(' ');

/// "5,000" → 5000; "2.5" stays as it is (handled by [_decimal]).
int? _parseWhole(String text) => int.tryParse(text.replaceAll(',', ''));

String _decimal(String text) {
  final parts = text.replaceAll(',', '').split('.');
  final whole = int.tryParse(parts[0]);
  if (whole == null) return text;
  if (parts.length == 1 || parts[1].isEmpty) return numberWords(whole);
  return '${numberWords(whole)} point ${_digitsWords(parts[1])}';
}

String _bookPrefix(String? prefix) => switch (prefix?.toLowerCase()) {
  '1' || 'i' || '1st' => 'First ',
  '2' || 'ii' || '2nd' => 'Second ',
  '3' || 'iii' || '3rd' => 'Third ',
  _ => '',
};

final RegExp _bibleRef = RegExp(
  r'\b(?:([123]|I{1,3}|1st|2nd|3rd)\s*)?([A-Za-z]{2,14})\.?\s+(\d{1,3}):(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?(?:\s*,\s*(\d{1,3})(?!\s*:))?',
);
final RegExp _chapterOnly = RegExp(r'\b(?:([123]|1st|2nd|3rd)\s+)([A-Za-z]{2,14})\.?\s+(\d{1,3})\b(?!\s*[:.,]\d)');
final RegExp _time = RegExp(r'\b(\d{1,2}):(\d{2})\s*([ap])\.?\s?m\b', caseSensitive: false);
final RegExp _plainTime = RegExp(r'\b(\d{1,2}):(\d{2})\b');
final RegExp _date = RegExp(r'\b(\d{1,2})[/.](\d{1,2})[/.](\d{4})\b');
final RegExp _money = RegExp(r'(₦|\$|£|€)\s?(\d[\d,]*(?:\.\d+)?)(?:\s*(k|m|million|billion|thousand)\b)?', caseSensitive: false);
final RegExp _percent = RegExp(r'(\d[\d,]*(?:\.\d+)?)\s?%');
final RegExp _ordinal = RegExp(r'\b(\d+)(st|nd|rd|th)\b', caseSensitive: false);
final RegExp _range = RegExp(r'\b(\d+)\s?[-–]\s?(\d+)\b');
final RegExp _year = RegExp(r'(?<![\d,.])\b(1[1-9]\d\d|20\d\d)\b(?![\d,]|\.\d)');
final RegExp _number = RegExp(r'\d[\d,]*(?:\.\d+)?');

/// Short forms written out. Keys are matched as whole words, case-insensitive; a full stop after them is taken too.
const List<(String, String)> _shortForms = [
  (r'e\.\s?g\.?', 'for example'),
  (r'i\.\s?e\.?', 'that is'),
  (r'etc\.?', 'et cetera'),
  (r'vs\.?', 'versus'),
  (r'mr\.', 'Mister'),
  (r'mrs\.', 'Missus'),
  (r'dr\.', 'Doctor'),
  (r'prof\.', 'Professor'),
  (r'st\.(?=\s+[A-Z])', 'Saint'),
  (r'pst\.?(?=\s+[A-Z])', 'Pastor'),
  (r'no\.(?=\s*\d)', 'number'),
  (r'vv\.?(?=\s*\d)', 'verses'),
  (r'v\.(?=\s*\d)', 'verse'),
  (r'ch\.(?=\s*\d)', 'chapter'),
  (r'pg\.?(?=\s*\d)', 'page'),
  (r'p\.(?=\s*\d)', 'page'),
  (r'approx\.?', 'about'),
  (r'govt\.?', 'government'),
  (r'dept\.?', 'department'),
];

final List<(RegExp, String)> _shortFormRules = [
  for (final (pattern, words) in _shortForms) (RegExp('(?<![A-Za-z])$pattern(?![A-Za-z])', caseSensitive: false), words),
];

/// Writes the notes out in words the voice can say. Line breaks are kept.
String spokenText(String text) {
  var s = text;
  for (final (rule, words) in _shortFormRules) {
    s = s.replaceAll(rule, words);
  }

  // Bible references first: "1 Cor 13:4-7" → "First Corinthians chapter thirteen, verses four to seven".
  s = s.replaceAllMapped(_bibleRef, (m) {
    final book = _bibleBooks[m[2]!.toLowerCase()];
    if (book == null) return m[0]!;
    final chapter = numberWords(int.parse(m[3]!));
    final from = numberWords(int.parse(m[4]!));
    final to = m[5] == null ? null : numberWords(int.parse(m[5]!));
    final more = m[6] == null ? null : numberWords(int.parse(m[6]!));
    final verses = to != null
        ? 'verses $from to $to'
        : more != null
        ? 'verses $from and $more'
        : 'verse $from';
    return '${_bookPrefix(m[1])}$book chapter $chapter, $verses';
  });
  s = s.replaceAllMapped(_chapterOnly, (m) {
    final book = _bibleBooks[m[2]!.toLowerCase()];
    if (book == null) return m[0]!;
    return '${_bookPrefix(m[1])}$book ${numberWords(int.parse(m[3]!))}';
  });

  s = s.replaceAllMapped(_date, (m) {
    final day = int.parse(m[1]!);
    final month = int.parse(m[2]!);
    if (day < 1 || day > 31 || month < 1 || month > 12) return m[0]!;
    return 'the ${ordinalWords(day)} of ${_months[month - 1]}, ${yearWords(int.parse(m[3]!))}';
  });

  s = s.replaceAllMapped(_time, (m) {
    final hour = int.parse(m[1]!);
    final minute = int.parse(m[2]!);
    final half = m[3]!.toLowerCase() == 'a' ? 'a m' : 'p m';
    if (minute == 0) return '${numberWords(hour)} $half';
    return '${numberWords(hour)} ${minute < 10 ? 'oh ${numberWords(minute)}' : numberWords(minute)} $half';
  });
  s = s.replaceAllMapped(_plainTime, (m) {
    final minute = int.parse(m[2]!);
    final hour = numberWords(int.parse(m[1]!));
    if (minute == 0) return "$hour o'clock";
    return '$hour ${minute < 10 ? 'oh ${numberWords(minute)}' : numberWords(minute)}';
  });

  s = s.replaceAllMapped(_money, (m) {
    final unit = switch (m[1]) {
      '₦' => 'naira',
      r'$' => 'dollars',
      '£' => 'pounds',
      _ => 'euros',
    };
    final scale = switch (m[3]?.toLowerCase()) {
      'k' || 'thousand' => ' thousand',
      'm' || 'million' => ' million',
      'billion' => ' billion',
      _ => '',
    };
    return '${_decimal(m[2]!)}$scale $unit';
  });
  s = s.replaceAllMapped(_percent, (m) => '${_decimal(m[1]!)} percent');
  s = s.replaceAllMapped(_ordinal, (m) => ordinalWords(int.parse(m[1]!)));
  s = s.replaceAllMapped(_range, (m) => '${m[1]} to ${m[2]}');
  s = s.replaceAllMapped(_year, (m) => yearWords(int.parse(m[1]!)));
  s = s.replaceAllMapped(_number, (m) {
    final text = m[0]!;
    if (text.contains('.')) return _decimal(text);
    final whole = _parseWhole(text);
    if (whole == null) return text;
    // A long code or phone number is read digit by digit.
    if (!text.contains(',') && text.length > 9) return _digitsWords(text);
    return numberWords(whole);
  });

  s = s
      .replaceAll('&', ' and ')
      .replaceAll(RegExp(r'\s\+\s'), ' plus ')
      .replaceAll(RegExp(r'\s=\s'), ' equals ')
      .replaceAll(RegExp(r'(?<=\w)/(?=\w)'), ' or ')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  return s;
}
