import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/firmware.dart';
import 'firmware_update_test.dart' show package;

Uint8List recovery(Uint8List zip) {
  final binary = ZipDecoder()
      .decodeBytes(zip)
      .findFile('firmware.bin')!
      .content;
  final bytes = Uint8List(512);
  final fields = ByteData.sublistView(bytes);
  for (final entry in {
    0: 0x0a324655,
    4: 0x9e5d5157,
    8: 0x2000,
    12: 0x26000,
    16: 256,
    20: 0,
    24: 1,
    28: 0x239a0029,
    508: 0x0ab16f30,
  }.entries) {
    fields.setUint32(entry.key, entry.value, Endian.little);
  }
  bytes.fillRange(32, 288, 255);
  bytes.setRange(32, 32 + binary.length, binary);
  return bytes;
}

void main() {
  test(
    'USB recovery reproduces the verified application and refuses system regions',
    () {
      final zip = package(), image = FirmwareImage.parse(package());
      final valid = recovery(zip);
      verifyRecoveryUf2(valid, image);
      for (final mutation in [12, 28, 40, 508]) {
        final bad = Uint8List.fromList(valid);
        bad[mutation] ^= 1;
        expect(() => verifyRecoveryUf2(bad, image), throwsFormatException);
      }
      expect(
        () =>
            verifyRecoveryUf2(Uint8List.fromList([...valid, ...valid]), image),
        throwsFormatException,
      );
      final system = Uint8List.fromList(valid);
      ByteData.sublistView(system).setUint32(12, 0x1000, Endian.little);
      expect(() => verifyRecoveryUf2(system, image), throwsFormatException);
    },
  );
}
