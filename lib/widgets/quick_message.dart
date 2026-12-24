import 'package:flutter/material.dart';

/// A short message at the bottom ("Shuffle on", "Bookmark added", "Deleted") that goes away by itself after about
/// 2 seconds; a newer message replaces the one showing (phone test round 1: messages stayed too long).
/// [actionLabel] adds one button; the message still goes away by itself (Flutter would otherwise keep it).
void showQuickMessage(
  BuildContext context,
  String text, {
  IconData? icon,
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 2),
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: icon == null
            ? Text(text)
            : Row(
                children: [
                  Icon(icon, size: 20, color: Theme.of(context).colorScheme.onInverseSurface),
                  const SizedBox(width: 12),
                  Expanded(child: Text(text)),
                ],
              ),
        duration: actionLabel == null ? duration : duration + const Duration(seconds: 2),
        persist: false,
        action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      ),
    );
}
