// One measured result of the S1 test lab, and the table Michael copies back. Pure Dart.
import '../../../utils/formatters.dart';

class LabResult {
  const LabResult({
    required this.action,
    required this.file,
    required this.ok,
    this.elapsedMs,
    this.expectedMs,
    this.actualMs,
    this.method,
    this.sizeBytes,
    this.note = '',
  });

  /// Play, Cut, Join, Waveform …
  final String action;
  final String file;
  final bool ok;
  final int? elapsedMs;
  final int? expectedMs;
  final int? actualMs;

  /// For exports: "copied" (no quality loss) or the encoder name.
  final String? method;
  final int? sizeBytes;
  final String note;

  /// Saved length minus wanted length (positive = longer than wanted).
  int? get diffMs => expectedMs == null || actualMs == null ? null : actualMs! - expectedMs!;

  static const String tableHeader =
      '| action | file | ok | took | wanted | got | diff ms | method | size | note |\n'
      '|---|---|---|---|---|---|---|---|---|---|';

  String toTableRow() {
    String time(int? ms) => ms == null ? '' : formatDuration(Duration(milliseconds: ms), tenths: true);
    String seconds(int? ms) => ms == null ? '' : '${(ms / 1000).toStringAsFixed(1)} s';
    String size(int? b) => b == null ? '' : '${(b / 1024 / 1024).toStringAsFixed(2)} MB';
    String clean(String s) => s.replaceAll('|', '/').replaceAll('\n', ' ');
    return '| $action | ${clean(file)} | ${ok ? 'yes' : 'NO'} | ${seconds(elapsedMs)} | ${time(expectedMs)} | '
        '${time(actualMs)} | ${diffMs ?? ''} | ${method ?? ''} | ${size(sizeBytes)} | ${clean(note)} |';
  }

  static String table(Iterable<LabResult> results) => [tableHeader, for (final r in results) r.toTableRow()].join('\n');
}
