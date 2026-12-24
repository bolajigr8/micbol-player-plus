import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../core/platform/ringtone_channel.dart';

/// "Set as ringtone" (D-29): choose ringtone / notification / alarm → if needed, explain and open "Modify system
/// settings" → when the person comes back with it switched on, it is set. [uri] must be a content:// address.
/// [context] must be a page that stays open (not a sheet that is closing).
Future<void> setAsRingtone(BuildContext context, String uri) async {
  final messenger = ScaffoldMessenger.of(context);
  final channel = ProviderScope.containerOf(context, listen: false).read(ringtoneProvider);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(duration: const Duration(seconds: 2), content: Text(text)));

  final kind = await showModalBottomSheet<RingtoneKind>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
            child: Text(AppStrings.setAs, style: Theme.of(context).textTheme.titleMedium),
          ),
          for (final (kind, icon, text) in const [
            (RingtoneKind.ringtone, Icons.ring_volume_rounded, AppStrings.phoneRingtone),
            (RingtoneKind.notification, Icons.notifications_active_outlined, AppStrings.notificationSound),
            (RingtoneKind.alarm, Icons.alarm_rounded, AppStrings.alarmSound),
          ])
            ListTile(leading: Icon(icon), title: Text(text), onTap: () => Navigator.pop(context, kind)),
        ],
      ),
    ),
  );
  if (kind == null || !context.mounted) return;

  if (!await channel.canWrite()) {
    if (!context.mounted) return;
    final open = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(AppStrings.ringtoneAllowTitle),
        content: const Text(AppStrings.ringtoneAllowBody),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text(AppStrings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text(AppStrings.openSettings)),
        ],
      ),
    );
    if (open != true) return;
    final back = _nextResume();
    if (!await channel.openSettings()) {
      say(AppStrings.ringtoneFailed);
      return;
    }
    await back;
    if (!await channel.canWrite()) {
      say(AppStrings.ringtoneNotAllowed);
      return;
    }
  }

  final result = await channel.set(uri, kind);
  say(switch (result) {
    RingtoneResult.done => switch (kind) {
      RingtoneKind.ringtone => AppStrings.ringtoneDone,
      RingtoneKind.notification => AppStrings.notificationDone,
      RingtoneKind.alarm => AppStrings.alarmDone,
    },
    RingtoneResult.needsPermission => AppStrings.ringtoneNotAllowed,
    RingtoneResult.notInLibrary => AppStrings.ringtoneNotInLibrary,
    RingtoneResult.failed => AppStrings.ringtoneFailed,
  });
}

/// Completes when the app comes back to the front (after the settings screen), or after 5 minutes.
Future<void> _nextResume() {
  final done = Completer<void>();
  late final AppLifecycleListener listener;
  listener = AppLifecycleListener(
    onResume: () {
      if (!done.isCompleted) done.complete();
    },
  );
  return done.future.timeout(const Duration(minutes: 5), onTimeout: () {}).whenComplete(listener.dispose);
}
