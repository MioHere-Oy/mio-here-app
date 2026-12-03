import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/firmware_update.dart';
import 'package:miohere_app/protocol/firmware.dart';
import 'package:miohere_app/ui/firmware_update_dialog.dart';

const target = (id: 'radio-a', hardware: 'MioHere T9', publicKey: 'key-a');

Uint8List package({
  int binarySize = 128,
  String board = 'miohere_t9',
  String version = 'v1.18.0',
  bool corrupt = false,
  bool badInit = false,
  bool systemUpdate = false,
  bool badVector = false,
  String metadataName = 'miohere.json',
}) {
  final binary = Uint8List(binarySize);
  ByteData.sublistView(binary)
    ..setUint32(0, 0x20040000, Endian.little)
    ..setUint32(4, badVector ? 0x1001 : 0x26041, Endian.little);
  final init = Uint8List(14);
  ByteData.sublistView(init)
    ..setUint16(0, 82, Endian.little)
    ..setUint16(2, 0xFFFF, Endian.little)
    ..setUint32(4, 0xFFFFFFFF, Endian.little)
    ..setUint16(8, 1, Endian.little)
    ..setUint16(10, badInit ? 0x100 : 0xB6, Endian.little)
    ..setUint16(12, firmwareCrc16(binary), Endian.little);
  final metadata = {
    'schema': 1,
    'board': board,
    'hardware': FirmwareImage.boards[board],
    'version': version,
    'application_start': 0x26000,
    'application_size': binary.length,
    'sha256': sha256.convert(binary).toString(),
  };
  if (corrupt) binary[100] = 1;
  final archive = Archive();
  void add(String name, List<int> bytes) =>
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
  add('firmware.bin', binary);
  add('firmware.dat', init);
  add(metadataName, utf8.encode(jsonEncode(metadata)));
  add(
    'manifest.json',
    utf8.encode(
      jsonEncode({
        'manifest': {
          'dfu_version': 0.5,
          'application': {
            'bin_file': 'firmware.bin',
            'dat_file': 'firmware.dat',
          },
          if (systemUpdate) 'bootloader': {'bin_file': 'firmware.bin'},
        },
      }),
    ),
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  test(
    'MioHere OTA metadata is required and ambiguous packages are rejected',
    () {
      expect(FirmwareImage.parse(package()).board, 'miohere_t9');
      expect(
        () => FirmwareImage.parse(package(metadataName: 'other.json')),
        throwsFormatException,
      );
      final archive = ZipDecoder().decodeBytes(package());
      final meta = archive.findFile('miohere.json')!.content;
      archive.addFile(ArchiveFile('other.json', meta.length, meta));
      expect(
        () => FirmwareImage.parse(
          Uint8List.fromList(ZipEncoder().encode(archive)),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'OTA permits the application boundary but refuses the first issuance byte',
    () {
      const maxApplicationBytes = 0xCC000 - 0x26000;
      expect(
        FirmwareImage.parse(package(binarySize: maxApplicationBytes)).size,
        maxApplicationBytes,
      );
      expect(
        () => FirmwareImage.parse(package(binarySize: maxApplicationBytes + 1)),
        throwsFormatException,
      );
    },
  );
  test(
    'stopping requests native cancellation but waits for terminal result',
    () async {
      final radio = FakeRadio(), transfer = StoppableTransfer();
      final update = FirmwareUpdate(
        radio,
        transfer,
        FirmwareImage.parse(package()),
        target,
      );
      final running = update.start();
      await Future<void>.delayed(Duration.zero);
      expect(update.canStop, isTrue);
      await update.stop();
      expect(transfer.stopped, isTrue);
      expect(update.active, isTrue);
      expect(update.canStop, isFalse);
      transfer.pending!.completeError(
        StateError('Firmware update was interrupted'),
      );
      await running;
      expect(update.phase, UpdatePhase.failed);
      expect(update.error, contains('interrupted'));
      expect(radio.reconnections, 0);
    },
  );

  test('journal failure prevents Bluetooth release and transfer', () async {
    final radio = FakeRadio(), transfer = FakeTransfer();
    final update = FirmwareUpdate(
      radio,
      transfer,
      FirmwareImage.parse(package()),
      target,
      beforeStart: () async => throw FileSystemException('Disk full'),
    );
    await update.start();
    expect(update.phase, UpdatePhase.failed);
    expect(radio.prepared, 0);
    expect(transfer.calls, 0);
  });
  test(
    'restored update checks version without reflashing before clearing record',
    () async {
      final radio = FakeRadio()..current = null;
      final transfer = FakeTransfer();
      var cleared = false;
      final update = FirmwareUpdate(
        radio,
        transfer,
        FirmwareImage.parse(package()),
        target,
        recovering: true,
        afterReconnect: () async {
          cleared = true;
        },
      );
      expect(update.phase, UpdatePhase.failed);
      await update.reconnect();
      expect(update.phase, UpdatePhase.complete);
      expect(transfer.calls, 0);
      expect(cleared, isTrue);
    },
  );
  test(
    'restored old firmware keeps the recovery record and permits retry',
    () async {
      final radio = FakeRadio()
        ..current = null
        ..reportedVersion = 'v1.17.0';
      final transfer = FakeTransfer();
      var cleared = false;
      final update = FirmwareUpdate(
        radio,
        transfer,
        FirmwareImage.parse(package()),
        target,
        recovering: true,
        afterReconnect: () async {
          cleared = true;
        },
      );
      await update.reconnect();
      expect(update.phase, UpdatePhase.failed);
      expect(cleared, isFalse);
      radio.reportedVersion = 'v1.18.0';
      await update.start();
      expect(update.phase, UpdatePhase.complete);
      expect(transfer.calls, 1);
      expect(cleared, isTrue);
    },
  );

  test(
    'preparing reconnects the known target if a native save dialog released BLE',
    () async {
      final radio = FakeRadio()..current = null;
      final update = FirmwareUpdate(
        radio,
        FakeTransfer(),
        FirmwareImage.parse(package()),
        target,
      );
      await update.start();
      expect(update.phase, UpdatePhase.complete);
      expect(radio.prepared, 1);
      expect(radio.reconnections, 2);
    },
  );

  test(
    'same device with an old version is not reported as a successful update',
    () async {
      final radio = FakeRadio()..reportedVersion = 'v1.17.0';
      final update = FirmwareUpdate(
        radio,
        FakeTransfer(),
        FirmwareImage.parse(package()),
        target,
      );
      await update.start();
      expect(update.phase, UpdatePhase.failed);
      expect(update.error, contains('has not switched'));
    },
  );

  test('Legacy CRC agrees with the CRC-CCITT-FALSE reference vector', () {
    expect(firmwareCrc16(ascii.encode('123456789')), 0x29B1);
  });

  test(
    'OTA package requires matching board, integrity, vectors and application-only scope',
    () {
      final image = FirmwareImage.parse(package());
      expect(image.size, 128);
      image.checkHardware('MioHere T9');
      expect(() => image.checkHardware('LilyGo T-Echo'), throwsFormatException);
      FirmwareImage.parse(
        package(board: 'lilygo_t_echo'),
      ).checkHardware('LilyGo T-Echo');
      for (final bytes in [
        package(corrupt: true),
        package(badInit: true),
        package(systemUpdate: true),
        package(badVector: true),
        package(board: 'unknown'),
        Uint8List(50),
        Uint8List(FirmwareImage.maxZipSize + 1),
      ]) {
        expect(() => FirmwareImage.parse(bytes), throwsFormatException);
      }
    },
  );

  test(
    'Python-produced real board packages are accepted by Flutter',
    () {
      // Opt-in integration against explicitly supplied, real firmware artifacts.
      final buildRoot = Platform.environment['MIOHERE_FIRMWARE_BUILD_ROOT']!;
      for (final entry in {
        'miohere_t9_companion_ble': 'miohere_t9',
        'lilygo_t_echo_companion_ble': 'lilygo_t_echo',
        'miohere-card': 'miohere_card',
      }.entries) {
        final file = File(
          '$buildRoot/${entry.key}/miohere-${entry.value}-ota.zip',
        );
        expect(
          file.existsSync(),
          isTrue,
          reason: 'Missing explicit board artifact: ${entry.value}',
        );
        final image = FirmwareImage.parse(file.readAsBytesSync());
        expect(image.board, entry.value);
        expect(image.version, matches(r'^MioHere-\d+\.\d+\.\d+$'));
        final binary = ZipDecoder()
            .decodeBytes(file.readAsBytesSync())
            .findFile('firmware.bin')!
            .content;
        expect(latin1.decode(binary), contains(image.version));
        expect(image.size, greaterThan(250000));
        if (image.board == 'miohere_card') {
          expect(
            () => image.checkHardware('MioHere T9'),
            throwsFormatException,
          );
        }
      }
    },
    skip: Platform.environment.containsKey('MIOHERE_FIRMWARE_BUILD_ROOT')
        ? false
        : 'Set MIOHERE_FIRMWARE_BUILD_ROOT to built firmware environments',
  );

  test(
    '100% transfer progress does not complete update before DFU and identity reconnect',
    () async {
      final radio = FakeRadio();
      final transfer = FakeTransfer()..pending = Completer<void>();
      final update = FirmwareUpdate(
        radio,
        transfer,
        FirmwareImage.parse(package()),
        target,
      );
      final running = update.start();
      await Future<void>.delayed(Duration.zero);
      expect(radio.prepared, 1);
      expect(update.percent, 100);
      expect(update.phase, UpdatePhase.transferring);
      await update.start();
      expect(transfer.calls, 1);
      transfer.pending!.complete();
      await running;
      expect(update.phase, UpdatePhase.complete);
      expect(radio.reconnections, 1);
      await update.start();
      expect(transfer.calls, 1);
      update.dispose();
    },
  );

  test('rejects switching radio between confirmation and transfer', () async {
    final radio = FakeRadio()
      ..current = (id: 'radio-b', hardware: 'MioHere T9', publicKey: 'key-b');
    final transfer = FakeTransfer();
    final update = FirmwareUpdate(
      radio,
      transfer,
      FirmwareImage.parse(package()),
      target,
    );
    await update.start();
    expect(update.phase, UpdatePhase.failed);
    expect(transfer.calls, 0);
    expect(radio.prepared, 0);
    update.dispose();
  });

  test(
    'failed DFU can retry its known bootloader without a Companion connection',
    () async {
      final radio = FakeRadio();
      final transfer = FakeTransfer()..fail = true;
      final update = FirmwareUpdate(
        radio,
        transfer,
        FirmwareImage.parse(package()),
        target,
      );
      await update.start();
      expect(update.phase, UpdatePhase.failed);
      expect(radio.reconnections, 0);
      transfer.fail = false;
      await update.start();
      expect(update.phase, UpdatePhase.complete);
      expect(radio.prepared, 1);
      expect(transfer.calls, 2);
      update.dispose();
    },
  );

  test('reconnection failure retries connection without reflashing', () async {
    final radio = FakeRadio()..failReconnect = true;
    final transfer = FakeTransfer();
    final update = FirmwareUpdate(
      radio,
      transfer,
      FirmwareImage.parse(package()),
      target,
    );
    await update.start();
    expect(update.phase, UpdatePhase.reconnectFailed);
    await update.start();
    expect(transfer.calls, 1);
    radio.failReconnect = false;
    await update.reconnect();
    expect(update.phase, UpdatePhase.complete);
    expect(transfer.calls, 1);
    update.dispose();
  });

  test('unexpected post-update identity is not reported as success', () async {
    final radio = FakeRadio()
      ..replacement = (
        id: 'radio-a',
        hardware: 'MioHere T9',
        publicKey: 'changed',
      );
    final update = FirmwareUpdate(
      radio,
      FakeTransfer(),
      FirmwareImage.parse(package()),
      target,
    );
    await update.start();
    expect(update.phase, UpdatePhase.reconnectFailed);
    expect(update.error, contains('does not match the connected radio'));
    update.dispose();
  });

  testWidgets(
    'OTA requires explicit install and holds dialog until transfer completes',
    (tester) async {
      final transfer = FakeTransfer()..pending = Completer<void>();
      final update = FirmwareUpdate(
        FakeRadio(),
        transfer,
        FirmwareImage.parse(package()),
        target,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => FirmwareUpdateDialog(update: update),
                ),
                child: const Text('Open update'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open update'));
      await tester.pumpAndSettle();
      expect(transfer.calls, 0);
      expect(find.textContaining('MioHere T9'), findsOneWidget);
      await tester.tap(find.text('Install update'));
      await tester.pump();
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Close'))
            .onPressed,
        isNull,
      );
      expect(find.text('Install update'), findsNothing);
      transfer.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Update complete. Radio reconnected.'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(FirmwareUpdateDialog), findsNothing);
      update.dispose();
    },
  );
}

class FakeRadio implements FirmwareRadio {
  String reportedVersion = 'v1.18.0';
  @override
  String? get firmwareVersion => reportedVersion;
  UpdateTarget? current = target;
  UpdateTarget replacement = target;
  int prepared = 0;
  int reconnections = 0;
  bool failReconnect = false;
  @override
  UpdateTarget? get updateTarget => current;
  @override
  Future<void> prepareFirmwareUpdate() async {
    prepared++;
    current = null;
  }

  @override
  Future<void> reconnectAfterUpdate(String id) async {
    reconnections++;
    if (failReconnect) throw StateError('Offline');
    current = replacement;
  }
}

class FakeTransfer implements FirmwareTransfer {
  int calls = 0;
  bool fail = false;
  Completer<void>? pending;
  @override
  Future<void> upload(
    String id,
    FirmwareImage image,
    void Function(int, String) progress,
  ) async {
    calls++;
    if (id != target.id) throw StateError('Wrong target');
    if (fail) throw StateError('Transfer failed');
    progress(100, 'Validating firmware');
    await pending?.future;
  }
}

class StoppableTransfer extends FakeTransfer
    implements CancellableFirmwareTransfer {
  StoppableTransfer() {
    pending = Completer<void>();
  }
  bool stopped = false;
  @override
  Future<void> cancel(String id) async {
    stopped = true;
  }
}
