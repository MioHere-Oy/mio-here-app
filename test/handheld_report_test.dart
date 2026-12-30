import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/handheld_report.dart';

void main() {
  const fixture = String.fromEnvironment('T9_REPORT_VECTOR');
  final bytes = fixture.isNotEmpty
      ? File(fixture).readAsBytesSync()
      : Uint8List.fromList([
          ...readHandheldReport,
          0,
          0,
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          0,
          201,
          12,
          107,
          13,
          ...'Helsinki '.codeUnits,
          195,
          164,
          195,
          182,
        ]);
  test(
    'read only the selected T9 message, with UTC seconds converted to milliseconds',
    () {
      final result = decodeHandheldReport(bytes)!;
      expect(result.node, '0001020304050607');
      expect(result.text, 'Helsinki äö');
      expect(result.receivedAt, 1796000000000);
      expect(
        decodeHandheldReport(Uint8List.fromList([...readHandheldReport, 1])),
        isNull,
      );
    },
  );
  test('refuse malformed, extra, truncated or unrelated replies', () {
    for (var i = 0; i < bytes.length; i++) {
      expect(
        () => decodeHandheldReport(bytes.sublist(0, i)),
        throwsFormatException,
      );
    }
    for (final i in [0, 1, 2, 3, 4, 5, 18, 19, 31]) {
      final bad = Uint8List.fromList(bytes)..[i] = i == 19 ? 0 : 255;
      expect(() => decodeHandheldReport(bad), throwsFormatException);
    }
    expect(
      () => decodeHandheldReport(Uint8List.fromList([...bytes, 0])),
      throwsFormatException,
    );
  });
}
