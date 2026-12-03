import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/maintenance.dart';

void main() {
  test('foreground lease frames are distinct from unpair commands', () {
    expect(foregroundCommand(true), [0xf0, 0x4d, 0x48, 1, 3, 1]);
    expect(foregroundCommand(false), [0xf0, 0x4d, 0x48, 1, 3, 0]);
    verifyForegroundReply(Uint8List.fromList([0xf0, 0x4d, 0x48, 1, 3, 0]));
    expect(
      () => verifyForegroundReply(
        Uint8List.fromList([0xf0, 0x4d, 0x48, 1, 2, 0]),
      ),
      throwsStateError,
    );
    expect(
      () => verifyForegroundReply(
        Uint8List.fromList([0xf0, 0x4d, 0x48, 1, 3, 1]),
      ),
      throwsStateError,
    );
  });
}
