/// MICBOL Player Plus (D-40): the recommended choice for a link, with the reasons. Pure Dart (unit-tested).
///
/// Data is expensive and phones are small: long talks → sound only; mobile data → a smaller picture; not enough
/// space → warn before downloading.
library;

import 'download_choice.dart';
import 'media_info.dart';
import 'sites.dart';

enum Network { wifi, mobile, none, unknown }

enum AdviceReason {
  /// Long talk / sermon / music: sound only is ~10 times smaller.
  longTalkSound,

  /// A music / sound site.
  soundSite,

  /// On mobile data: a smaller picture.
  mobileData,

  /// On Wi-Fi: good picture.
  wifi,

  /// Short clip: best picture costs little.
  shortClip,

  /// A big list: smaller choice.
  bigList,

  /// Not enough free space for this choice.
  noSpace,

  /// Little free space left after downloading.
  lowSpace,

  /// Some list items are private / deleted and will be skipped.
  skippedItems,

  /// It is live now / starts later.
  liveNow,
  upcoming,

  /// The site often needs a login; public posts work.
  loginOften,

  /// No internet now.
  offline,
}

class Advice {
  const Advice(this.choice, this.reasons, {this.bytes});

  /// The recommended choice.
  final DownloadChoice choice;
  final List<AdviceReason> reasons;

  /// About how big it is (null = not known).
  final int? bytes;

  bool get blocked => reasons.contains(AdviceReason.liveNow) || reasons.contains(AdviceReason.upcoming);
}

/// Long enough to be a talk, a sermon, a lesson or a long mix.
const double longSeconds = 25 * 60;

/// Short clips (reels, shorts, statuses).
const double shortSeconds = 3 * 60;

Advice recommend(
  MediaInfo info,
  Site site, {
  required Network network,
  required int freeBytes,
  DownloadChoice base = const DownloadChoice(),
}) {
  final reasons = <AdviceReason>[];
  var choice = base;
  final seconds = info.isList ? info.listSeconds : (info.duration ?? 0);
  final perItem = info.isList && info.entries.isNotEmpty ? seconds / info.entries.length : seconds;
  final videoHeights = info.heights;
  final hasPicture = info.isList || videoHeights.isNotEmpty || info.formats.isEmpty;

  if (network == Network.none) reasons.add(AdviceReason.offline);
  if (info.live == LiveState.live) reasons.add(AdviceReason.liveNow);
  if (info.live == LiveState.upcoming) reasons.add(AdviceReason.upcoming);
  if (site.loginOften) reasons.add(AdviceReason.loginOften);

  if (site.soundSite || !hasPicture) {
    choice = choice.copyWith(kind: SaveKind.audio);
    if (site.soundSite) reasons.add(AdviceReason.soundSite);
  } else if (perItem >= longSeconds) {
    choice = choice.copyWith(kind: SaveKind.audio);
    reasons.add(AdviceReason.longTalkSound);
  } else {
    choice = choice.copyWith(kind: SaveKind.video);
  }

  // Picture size for the network; short clips can be sharp.
  final short = perItem > 0 && perItem <= shortSeconds || site.shortVideos;
  VideoQuality quality;
  if (short) {
    quality = network == Network.mobile ? VideoQuality.p720 : VideoQuality.p1080;
    reasons.add(AdviceReason.shortClip);
  } else if (network == Network.mobile) {
    quality = perItem >= 60 * 60 ? VideoQuality.p360 : VideoQuality.p480;
    reasons.add(AdviceReason.mobileData);
  } else if (network == Network.wifi) {
    quality = perItem >= 60 * 60 ? VideoQuality.p720 : VideoQuality.p1080;
    reasons.add(AdviceReason.wifi);
  } else {
    quality = VideoQuality.p720;
  }
  if (info.isList && (info.listCount ?? info.entries.length) > 20) {
    reasons.add(AdviceReason.bigList);
    if (quality.height != null && quality.height! > 480) quality = VideoQuality.p480;
  }
  // Never recommend more than the video has.
  if (videoHeights.isNotEmpty && quality.height != null && videoHeights.first < quality.height!) {
    quality = VideoQuality.values.firstWhere(
      (q) => q.height != null && q.height! <= videoHeights.first,
      orElse: () => VideoQuality.best,
    );
  }
  choice = choice.copyWith(quality: quality, wholeList: info.isList || base.wholeList);
  if (info.isList && info.unavailableCount > 0) reasons.add(AdviceReason.skippedItems);

  // Space: smaller choices until it fits; then warn.
  var bytes = estimateBytes(info, choice);
  if (bytes != null && bytes + _reserve > freeBytes && choice.kind == SaveKind.video) {
    for (final q in const [VideoQuality.p480, VideoQuality.p360, VideoQuality.p240]) {
      if (q.height! >= (choice.quality.height ?? 9999)) continue;
      final smaller = choice.copyWith(quality: q);
      final b = estimateBytes(info, smaller);
      choice = smaller;
      bytes = b;
      if (b == null || b + _reserve <= freeBytes) break;
    }
  }
  if (bytes != null && bytes + _reserve > freeBytes) {
    reasons.add(AdviceReason.noSpace);
  } else if (bytes != null && freeBytes - bytes < 1024 * 1024 * 1024) {
    reasons.add(AdviceReason.lowSpace);
  }
  return Advice(choice, reasons, bytes: bytes);
}

/// Kept free for the phone itself.
const int _reserve = 200 * 1024 * 1024;

/// Will [bytes] fit in [freeBytes] (keeping some room for the phone)?
bool fitsIn(int? bytes, int freeBytes) => bytes == null || bytes + _reserve <= freeBytes;
