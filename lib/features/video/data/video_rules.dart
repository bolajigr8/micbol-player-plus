/// Video screen rules (S4): picture shapes, gesture maths, subtitle sizes. Pure Dart (no Flutter), unit-tested.
library;

/// "Fit screen" chip: whole picture · fill the screen (edges cut) · forced 16:9 · forced 4:3.
enum VideoFit {
  fit('Fit screen', null),
  fill('Fill screen', null),
  wide('16:9', 16 / 9),
  classic('4:3', 4 / 3);

  const VideoFit(this.label, this.aspectRatio);

  final String label;

  /// Forced shape, or null = the video's own shape.
  final double? aspectRatio;

  VideoFit get next => VideoFit.values[(index + 1) % VideoFit.values.length];
}

/// Double-tap left / right.
const Duration videoSkipStep = Duration(seconds: 10);

/// Subtitle sizes offered (1 = normal).
const List<double> subtitleScales = [0.8, 1.0, 1.3, 1.6];

/// Subtitle delay buttons move by this much; limited to ±[maxSubtitleDelay].
const Duration subtitleDelayStep = Duration(milliseconds: 250);
const Duration maxSubtitleDelay = Duration(seconds: 30);

/// Pinch zoom limits.
const double minZoom = 1;
const double maxZoom = 4;

/// Name shown for a subtitle / sound track: its title, else its language, else "Track 2".
String trackLabel(String? title, String? language, int number) {
  final t = title?.trim() ?? '';
  if (t.isNotEmpty) return t;
  final l = language?.trim() ?? '';
  if (l.isNotEmpty) return _languageNames[l.toLowerCase()] ?? l.toUpperCase();
  return 'Track $number';
}

const Map<String, String> _languageNames = {
  'en': 'English',
  'eng': 'English',
  'fr': 'French',
  'fre': 'French',
  'fra': 'French',
  'yo': 'Yoruba',
  'yor': 'Yoruba',
  'ha': 'Hausa',
  'hau': 'Hausa',
  'ig': 'Igbo',
  'ibo': 'Igbo',
  'pcm': 'Pidgin',
  'ar': 'Arabic',
  'ara': 'Arabic',
  'es': 'Spanish',
  'spa': 'Spanish',
  'pt': 'Portuguese',
  'por': 'Portuguese',
  'hi': 'Hindi',
  'hin': 'Hindi',
  'ko': 'Korean',
  'kor': 'Korean',
  'ja': 'Japanese',
  'jpn': 'Japanese',
  'zh': 'Chinese',
  'chi': 'Chinese',
  'zho': 'Chinese',
};

/// Sideways swipe: a full screen width moves up to [fullWidthSpan]; for short videos half their length.
Duration seekTarget({
  required Duration from,
  required double dx,
  required double width,
  required Duration length,
  Duration fullWidthSpan = const Duration(seconds: 90),
}) {
  if (width <= 0) return from;
  final half = length * 0.5;
  final span = length > Duration.zero && half < fullWidthSpan ? half : fullWidthSpan;
  return clampTime(from + span * (dx / width), length);
}

/// Up/down swipe on brightness or volume: a swipe over 80 % of [height] goes from 0 to 1. Up = more.
double levelAfterSwipe({required double from, required double dy, required double height}) {
  if (height <= 0) return from;
  return (from - dy / (height * 0.8)).clamp(0.0, 1.0);
}

/// Keeps a time inside 0…length (length 0 = unknown → only ≥ 0).
Duration clampTime(Duration t, Duration length) {
  if (t < Duration.zero) return Duration.zero;
  if (length > Duration.zero && t > length) return length;
  return t;
}

/// Subtitle delay label: "+0.5 s", "−1.25 s", "0 s".
String delayLabel(Duration delay) {
  final ms = delay.inMilliseconds;
  if (ms == 0) return '0 s';
  final whole = ms.abs() ~/ 1000;
  final rest = ms.abs() % 1000;
  final fraction = rest == 0 ? '' : '.${rest.toString().padLeft(3, '0').replaceFirst(RegExp(r'0+$'), '')}';
  return '${ms > 0 ? '+' : '−'}$whole$fraction s';
}

/// A chosen file is used as subtitles if its name ends in a subtitle type, or its text looks like one
/// (SRT / WebVTT time lines "00:01:02,000 --> …", or an ASS/SSA header). Stops a song or photo being "added".
bool looksLikeSubtitles(String name, String text) {
  if (text.trim().isEmpty) return false;
  final lower = name.toLowerCase();
  const types = ['.srt', '.ass', '.ssa', '.vtt', '.sub'];
  if (types.any(lower.endsWith)) return true;
  final head = text.length > 4000 ? text.substring(0, 4000) : text;
  return head.contains('-->') || head.contains('[Script Info]');
}

/// Speed while a finger is held on the video: double, or triple when double was already chosen.
double heldSpeed(double chosen) => chosen >= 2 ? 3 : 2;
