import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../constants/app_spacing.dart';
import '../../constants/app_strings.dart';
import '../../core/media/media_entry.dart';
import '../../core/services/routes.dart';
import '../../core/services/storage_service.dart';
import '../library/providers/library_providers.dart';
import '../player/providers/player_controller.dart';

/// True until the welcome screen was finished once (phone test round 1). Tests override it with false.
final welcomeNeededProvider = Provider<bool>(
  (ref) => !(ref.watch(storageServiceProvider).getBool(StorageKey.welcomeSeen) ?? false),
);

/// First start only: what the app offers in four short lines, then "Get started" asks Android for the music and
/// video access (and notifications) straight away, so the lists fill without more taps.
class WelcomeScreen extends ConsumerStatefulWidget {
  const WelcomeScreen({super.key});

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen> {
  bool _busy = false;

  Future<void> _start() async {
    if (_busy) return;
    setState(() => _busy = true);
    // Android's own questions, one after the other. A "Don't allow" is fine: the tabs offer it again.
    await ref.read(libraryAccessProvider(MediaKind.audio).notifier).request();
    await ref.read(libraryAccessProvider(MediaKind.video).notifier).request();
    await ref.read(notificationAskerProvider).askOnce();
    await ref.read(storageServiceProvider).setBool(StorageKey.welcomeSeen, true);
    ref.invalidate(welcomeNeededProvider);
    if (mounted) context.go(AppRoutes.home);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xl, AppSpacing.lg, AppSpacing.lg),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight - AppSpacing.xl - AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(18)),
                        child: Icon(Icons.play_arrow_rounded, size: 48, color: scheme.onPrimary),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      Text(
                        AppStrings.welcomeTitle,
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        AppStrings.welcomeBody,
                        style: theme.textTheme.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      for (final (icon, title, body) in _points)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: scheme.primaryContainer,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(icon, color: scheme.secondary),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(title, style: theme.textTheme.titleSmall),
                                    const SizedBox(height: 2),
                                    Text(
                                      body,
                                      style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: AppSpacing.md),
                      Text(
                        AppStrings.welcomeAccessNote,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      FilledButton(
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        onPressed: _busy ? null : () => unawaited(_start()),
                        child: _busy
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                            : const Text(AppStrings.getStarted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const List<(IconData, String, String)> _points = [
    (Icons.library_music_rounded, AppStrings.welcomePlayTitle, AppStrings.welcomePlayBody),
    (Icons.headphones_rounded, AppStrings.welcomeBackgroundTitle, AppStrings.welcomeBackgroundBody),
    (Icons.content_cut_rounded, AppStrings.welcomeCutTitle, AppStrings.welcomeCutBody),
    (Icons.lock_outline_rounded, AppStrings.welcomePrivateTitle, AppStrings.welcomePrivateBody),
  ];
}
