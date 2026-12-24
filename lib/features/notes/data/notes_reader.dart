import 'dart:convert';
import 'dart:io';

import 'package:pdfrx/pdfrx.dart';

/// Gets the text out of a notes file (D-37): a PDF (pdfrx / PDFium, on the phone) or a plain text file.
abstract interface class NotesReader {
  /// The text, pages separated by an empty line. Throws [NotesReadError] when there is no text to read.
  Future<String> read({required String path, required bool isPdf});
}

/// [code]: "no_text" (a scanned or photo-only PDF), "locked" (password), "unreadable".
class NotesReadError implements Exception {
  const NotesReadError(this.code);

  final String code;
}

class NotesReaderOnPhone implements NotesReader {
  @override
  Future<String> read({required String path, required bool isPdf}) async {
    if (!isPdf) {
      final bytes = await File(path).readAsBytes();
      try {
        return utf8.decode(bytes).replaceFirst('\uFEFF', '');
      } on FormatException {
        return latin1.decode(bytes);
      }
    }
    await pdfrxFlutterInitialize();
    PdfDocument? doc;
    try {
      doc = await PdfDocument.openFile(path);
      final pages = <String>[];
      for (final page in doc.pages) {
        final text = await page.loadText();
        final words = text?.fullText.trim() ?? '';
        if (words.isNotEmpty) pages.add(words);
      }
      final all = pages.join('\n\n');
      if (all.trim().isEmpty) throw const NotesReadError('no_text');
      return all;
    } on NotesReadError {
      rethrow;
    } on PdfPasswordException {
      throw const NotesReadError('locked');
    } on Object {
      throw const NotesReadError('unreadable');
    } finally {
      await doc?.dispose();
    }
  }
}
