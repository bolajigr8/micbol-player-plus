import 'package:flutter/material.dart';

import '../../../constants/app_spacing.dart';
import '../../../constants/app_strings.dart';

/// Settings → About → Privacy (S7): what the app does with the person's files, in plain words.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.privacyTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          Text(AppStrings.privacyIntro, style: theme.textTheme.titleMedium),
          const SizedBox(height: AppSpacing.md),
          for (final (title, body) in AppStrings.privacyPoints)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.xs),
                  Text(body, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
