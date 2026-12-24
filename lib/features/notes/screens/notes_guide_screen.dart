import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';
import '../../../core/platform/platform_providers.dart';
import '../../../widgets/app_header.dart';
import '../logic/notes_prompt.dart';

/// "Make a good PDF from your notes": the steps, the prompt for an AI chat (copy or send), and the pause marks.
class NotesGuideScreen extends ConsumerWidget {
  const NotesGuideScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const AppHeader(title: AppStrings.guideTitle),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          for (final step in const [AppStrings.guideStep1, AppStrings.guideStep2, AppStrings.guideStep3]) ...[
            Text(step, style: theme.textTheme.bodyMedium),
            const SizedBox(height: AppSpacing.sm),
          ],
          const SizedBox(height: AppSpacing.sm),
          Text(AppStrings.guidePrompt, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(notesAiPrompt.trim(), style: theme.textTheme.bodySmall),
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: notesAiPrompt));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text(AppStrings.guideCopied)));
            },
            icon: const Icon(Icons.copy_rounded),
            label: const Text(AppStrings.guideCopy),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: () => ref.read(shareProvider).shareText(notesAiPrompt),
            icon: const Icon(Icons.send_rounded),
            label: const Text(AppStrings.guideSend),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(AppStrings.guidePrivacy, style: theme.textTheme.bodySmall),
          const SizedBox(height: AppSpacing.lg),
          Text(AppStrings.guideMarks, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.xs),
          for (final (mark, meaning) in notesMarks)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(mark, style: theme.textTheme.bodyMedium?.copyWith(fontFamily: 'monospace')),
              subtitle: Text(meaning),
            ),
          const SizedBox(height: AppSpacing.xs),
          Text(AppStrings.guideMarksNote, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
