import '../../../constants/app_strings.dart';
import '../logic/advice.dart';
import '../logic/failure.dart';

/// Plain words for a recommendation reason.
String reasonText(AdviceReason r) => switch (r) {
  AdviceReason.longTalkSound => AppStrings.dlWhyLongTalk,
  AdviceReason.soundSite => AppStrings.dlWhySoundSite,
  AdviceReason.mobileData => AppStrings.dlWhyMobile,
  AdviceReason.wifi => AppStrings.dlWhyWifi,
  AdviceReason.shortClip => AppStrings.dlWhyShort,
  AdviceReason.bigList => AppStrings.dlWhyBigList,
  AdviceReason.noSpace => AppStrings.dlWhyNoSpace,
  AdviceReason.lowSpace => AppStrings.dlWhyLowSpace,
  AdviceReason.skippedItems => AppStrings.dlWhySkipped,
  AdviceReason.liveNow => AppStrings.dlErrLive,
  AdviceReason.upcoming => AppStrings.dlErrUpcoming,
  AdviceReason.loginOften => AppStrings.dlWhyLoginSite,
  AdviceReason.offline => AppStrings.dlWhyOffline,
};

/// Reasons shown as a warning (orange) rather than as a tip.
bool isWarning(AdviceReason r) => const {
  AdviceReason.noSpace,
  AdviceReason.lowSpace,
  AdviceReason.liveNow,
  AdviceReason.upcoming,
  AdviceReason.offline,
}.contains(r);

/// Plain words for why a download / reading failed.
String failureText(FailureKind kind) => switch (kind) {
  FailureKind.network => AppStrings.dlErrNetwork,
  FailureKind.tooManyRequests => AppStrings.dlErrBusy,
  FailureKind.botCheck => AppStrings.dlErrBot,
  FailureKind.forbidden => AppStrings.dlErrRefused,
  FailureKind.formatMissing => AppStrings.dlErrFormat,
  FailureKind.mergeFailed => AppStrings.dlErrJoin,
  FailureKind.subtitles || FailureKind.thumbnail => AppStrings.dlErrExtras,
  FailureKind.outdated => AppStrings.dlErrChanged,
  FailureKind.unsupported => AppStrings.dlErrUnsupported,
  FailureKind.private => AppStrings.dlErrPrivate,
  FailureKind.loginNeeded || FailureKind.clientNeedsLogin => AppStrings.dlErrLogin,
  FailureKind.ageLimit => AppStrings.dlErrAge,
  FailureKind.geoBlocked => AppStrings.dlErrCountry,
  FailureKind.removed => AppStrings.dlErrRemoved,
  FailureKind.live => AppStrings.dlErrLive,
  FailureKind.upcoming => AppStrings.dlErrUpcoming,
  FailureKind.membersOnly => AppStrings.dlErrMembers,
  FailureKind.paid => AppStrings.dlErrPaid,
  FailureKind.drm => AppStrings.dlErrProtected,
  FailureKind.storageFull => AppStrings.dlErrFull,
  FailureKind.cancelled => AppStrings.dlStopped,
  FailureKind.nothing => AppStrings.dlErrNothing,
  FailureKind.notReady => AppStrings.dlErrNotReady,
  FailureKind.unknown => AppStrings.dlErrUnknown,
};

/// "1:05:09" / "4:05" for seconds.
String lengthText(double? seconds) {
  if (seconds == null || seconds <= 0) return '';
  final s = seconds.round();
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final r = s % 60;
  return h > 0
      ? '$h:${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}'
      : '$m:${r.toString().padLeft(2, '0')}';
}
