import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/firmware_journal.dart';
import 'package:miohere_app/platform/firmware_server.dart';
import 'package:miohere_app/protocol/firmware.dart';
import 'firmware_update_test.dart' show package;

void main() {
  late Directory dir;
  late FirmwareJournal journal;
  const endpoint = 'https://updates.example/firmware/catalog.json';
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('miohere-journal-');
    journal = FirmwareJournal(dir, endpoint);
  });
  tearDown(() async => dir.delete(recursive: true));
  PendingFirmware fixture() {
    final zip = package(version: 'MioHere-0.5.12');
    final image = FirmwareImage.parse(zip);
    return PendingFirmware(
      (id: 'AA:BB:CC:DD:EE:01', hardware: 'MioHere T9', publicKey: '70' * 32),
      FirmwareRelease(
        image.board,
        image.version,
        Uri.parse('https://updates.example/firmware/app.zip'),
        zip.length,
        sha256.convert(zip).toString(),
        'Maintenance',
        recovery: FirmwareRecovery(
          Uri.parse('https://updates.example/firmware/app.uf2'),
          512,
          'ab' * 32,
          'GAT562-BOOT',
        ),
      ),
      image,
    );
  }

  test(
    'fresh instance restores exact target, verified image and recovery route',
    () async {
      expect(await journal.load(), isNull);
      final pending = fixture();
      await journal.save(pending);
      final loaded = (await FirmwareJournal(dir, endpoint).load())!;
      expect(loaded.target, pending.target);
      expect(loaded.image.zip, pending.image.zip);
      expect(loaded.release.recovery!.driveLabel, 'GAT562-BOOT');
      await journal.save(pending); // replacing a previous failed attempt
      await journal.clear();
      expect(await journal.load(), isNull);
    },
  );
  test('tampering, another server and wrong hardware fail closed', () async {
    final pending = fixture();
    await journal.save(pending);
    await expectLater(
      FirmwareJournal(dir, 'https://other.example/catalog.json').load(),
      throwsFormatException,
    );
    final file = File('${dir.path}/pending-firmware.json');
    final original =
        jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final modified = jsonDecode(jsonEncode(original)) as Map<String, dynamic>;
    modified['target']['hardware'] = 'MioHere Card';
    await file.writeAsString(jsonEncode(modified));
    await expectLater(journal.load(), throwsFormatException);
    original['release']['sha256'] = '00' * 32;
    await file.writeAsString(jsonEncode(original));
    await expectLater(journal.load(), throwsFormatException);
  });
}
