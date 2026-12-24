import 'package:flutter/material.dart';

import '../constants/app_strings.dart';

/// Asks for a short text (playlist name, bookmark note). Returns the trimmed text, or null when cancelled.
///
/// The dialog owns its text controller and disposes it itself, after its closing animation — disposing it right
/// after `showDialog` returns would crash while the dialog is still fading out.
Future<String?> showTextPrompt(
  BuildContext context, {
  required String title,
  required String hint,
  required String confirm,
  String initial = '',
  int? maxLength,
  int maxLines = 1,
}) => showDialog<String>(
  context: context,
  builder: (_) => _TextPromptDialog(
    title: title,
    hint: hint,
    confirm: confirm,
    initial: initial,
    maxLength: maxLength,
    maxLines: maxLines,
  ),
);

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.hint,
    required this.confirm,
    required this.initial,
    required this.maxLength,
    required this.maxLines,
  });

  final String title;
  final String hint;
  final String confirm;
  final String initial;
  final int? maxLength;
  final int maxLines;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _done() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        minLines: 1,
        maxLines: widget.maxLines,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: widget.maxLines == 1 ? (_) => _done() : null,
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text(AppStrings.cancel)),
        FilledButton(onPressed: _done, child: Text(widget.confirm)),
      ],
    );
  }
}
