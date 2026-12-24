import 'package:flutter_test/flutter_test.dart';
import 'package:micbol_player/features/dev/data/lab_result.dart';

void main() {
  test('diff is saved length minus wanted length', () {
    const r = LabResult(action: 'Cut', file: 'a.mp3', ok: true, expectedMs: 10000, actualMs: 10023);
    expect(r.diffMs, 23);
    expect(const LabResult(action: 'Cut', file: 'a', ok: false).diffMs, isNull);
  });

  test('table row is readable and safe for markdown', () {
    const r = LabResult(
      action: 'Cut',
      file: 'odd|name.mp3',
      ok: true,
      elapsedMs: 1530,
      expectedMs: 10000,
      actualMs: 10023,
      method: 'copied',
      sizeBytes: 1048576,
      note: 'saved in Music/MICBOL Player',
    );
    expect(
      r.toTableRow(),
      '| Cut | odd/name.mp3 | yes | 1.5 s | 0:10.0 | 0:10.0 | 23 | copied | 1.00 MB | saved in Music/MICBOL Player |',
    );
    expect(LabResult.table([r]).split('\n'), hasLength(3));
  });
}
