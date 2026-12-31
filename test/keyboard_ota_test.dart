import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/firmware_update.dart';
import 'package:miohere_app/protocol/firmware.dart';
import 'firmware_update_test.dart'
    show FakeRadio, FakeTransfer, package, target;

Uint8List relabel(Uint8List zip, String board, {String? version}) {
  final out = Archive();
  for (final file in ZipDecoder().decodeBytes(zip)) {
    if (file.name != 'miohere.json') {
      out.addFile(file);
      continue;
    }
    final meta = jsonDecode(utf8.decode(file.content)) as Map;
    meta['board'] = board;
    meta['hardware'] = FirmwareImage.boards[board];
    if (version != null) meta['version'] = version;
    final data = utf8.encode(jsonEncode(meta));
    out.addFile(ArchiveFile(file.name, data.length, data));
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

void main() {
  const keyboard = 'miohere_t9_keyboard';
  test(
    'a label alone cannot turn a legacy application into keyboard firmware',
    () {
      expect(
        () => FirmwareImage.parse(relabel(package(), keyboard)),
        throwsFormatException,
      );
    },
  );
  test('legacy T9 cannot receive new production releases', () {
    expect(
      () => FirmwareImage.parse(package(version: 'MioHere-0.11.2')),
      throwsFormatException,
    );
    expect(
      FirmwareImage.parse(package(version: 'MioHere-0.11.1')).board,
      'miohere_t9',
    );
  });
  const root = String.fromEnvironment('T9_OTA_BUILD_ROOT');
  test(
    'real keyboard, companion T9 and Card applications cannot be interchanged',
    () async {
      final environments = {
        keyboard: 'miohere_t9_keyboard',
        'miohere_t9': 'miohere_t9_companion_ble',
        'miohere_card': 'miohere-card',
      };
      final images = <String, FirmwareImage>{};
      for (final entry in environments.entries) {
        final bytes = File(
          '$root/${entry.value}/miohere-${entry.key}-ota.zip',
        ).readAsBytesSync();
        final image = FirmwareImage.parse(bytes);
        images[entry.key] = image;
        expect(image.board, entry.key);
        for (final board in environments.keys) {
          final actual = FirmwareImage.boards[board]!;
          if (board == entry.key) {
            image.checkHardware(actual);
            continue;
          }
          expect(() => image.checkHardware(actual), throwsFormatException);
          expect(
            () => FirmwareImage.parse(relabel(bytes, board)),
            throwsFormatException,
          );
        }
      }
      final image = images[keyboard]!;
      expect(
        () => FirmwareImage.parse(
          relabel(image.zip, keyboard, version: 'MioHere-99.99.99'),
        ),
        throwsFormatException,
      );
      final uf2 = File(
        '$root/miohere_t9_keyboard/firmware-t9-keyboard.uf2',
      ).readAsBytesSync();
      verifyRecoveryUf2(uf2, image);
      expect(
        () => verifyRecoveryUf2(uf2, images['miohere_t9']!),
        throwsFormatException,
      );
      for (final path in [
        'miohere_t9_companion_ble/firmware-t9.uf2',
        'miohere-card/firmware-card.uf2',
      ]) {
        expect(
          () => verifyRecoveryUf2(File('$root/$path').readAsBytesSync(), image),
          throwsFormatException,
        );
      }
      final selected = (
        id: target.id,
        hardware: image.hardware,
        publicKey: target.publicKey,
      );
      final radio = FakeRadio()
        ..current = selected
        ..replacement = target
        ..reportedVersion = image.version;
      final transfer = FakeTransfer();
      final update = FirmwareUpdate(radio, transfer, image, selected);
      await update.start();
      expect(update.phase, UpdatePhase.reconnectFailed);
      radio.replacement = selected;
      await update.reconnect();
      expect(update.phase, UpdatePhase.complete);
      expect(transfer.calls, 1);
      update.dispose();
    },
    skip: root.isEmpty
        ? 'Set T9_OTA_BUILD_ROOT to the three built targets'
        : false,
  );
}
