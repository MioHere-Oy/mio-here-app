import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/firmware_server.dart';
import 'firmware_update_test.dart' show package;

void main() {
  final zip = package(version: 'MioHere-0.5.7');
  Map<String, Object> release({
    String board = 'miohere_t9',
    String version = 'MioHere-0.5.7',
    String url = 'radio.zip',
  }) => {
    'board': board,
    'version': version,
    'url': url,
    'size': zip.length,
    'sha256': sha256.convert(zip).toString(),
    'notes': 'Pairing improvements',
  };
  FirmwareServer server(
    List<Map<String, Object>> entries, {
    Uint8List? download,
  }) => FirmwareServer(
    url: 'https://updates.example/firmware/catalog.json',
    fetch: (url, {required maxBytes}) async {
      final bytes = url.endsWith('catalog.json')
          ? Uint8List.fromList(
              utf8.encode(
                jsonEncode({
                  'type': 'miohere.firmware-catalog',
                  'schema': 1,
                  'releases': entries,
                }),
              ),
            )
          : download ?? zip;
      if (bytes.length > maxBytes) {
        throw const FormatException('Response exceeds bound');
      }
      return bytes;
    },
  );
  test(
    'legacy radios never select new keyboard or mislabelled releases',
    () async {
      final catalog = server([
        release(version: 'MioHere-0.11.1'),
        release(version: 'MioHere-0.11.2'),
        release(board: 'miohere_t9_keyboard', version: 'MioHere-0.11.2'),
        release(board: 'miohere_card', version: 'MioHere-0.11.2'),
      ]);
      expect(
        (await catalog.check('MioHere T9', 'MioHere-0.10.1'))!.version,
        'MioHere-0.11.1',
      );
      expect(await catalog.check('MioHere T9', 'MioHere-0.11.1'), isNull);
      for (final hw in ['MioHere Card', 'MioHere T9 Keyboard']) {
        expect(
          (await catalog.check(hw, 'MioHere-0.11.1'))!.version,
          'MioHere-0.11.2',
        );
      }
    },
  );
  test(
    'keyboard T9 accepts only its own catalog and binary identity',
    () async {
      final catalog = server([
        release(board: 'miohere_card', version: 'MioHere-9.0.0'),
        release(version: 'MioHere-8.0.0'),
        release(board: 'miohere_t9_keyboard'),
      ]);
      final match = await catalog.check('MioHere T9 Keyboard', 'MioHere-0.5.6');
      expect(match!.version, 'MioHere-0.5.7');
      // A correctly hashed legacy T9 ZIP is still the wrong board.
      await expectLater(
        catalog.download(match, 'MioHere T9 Keyboard'),
        throwsFormatException,
      );
      final onlyKeyboard = server([release(board: 'miohere_t9_keyboard')]);
      for (final model in ['MioHere T9', 'MioHere Card']) {
        expect(await onlyKeyboard.check(model, 'MioHere-0.5.6'), isNull);
      }
    },
  );
  test(
    'select newest matching board using numeric version comparison',
    () async {
      final s = server([
        release(version: 'MioHere-0.5.9'),
        release(version: 'MioHere-0.5.10'),
        release(board: 'miohere_card', version: 'MioHere-9.0.0'),
      ]);
      expect(
        (await s.check('MioHere T9', 'MioHere-0.5.6'))!.version,
        'MioHere-0.5.10',
      );
    },
  );
  test('release notes follow the selected App language', () async {
    final s = server([
      {
        ...release(),
        'notes': {
          'en': 'English release notes',
          'fi': 'Suomenkieliset julkaisutiedot',
        },
      },
    ]);
    expect(
      (await s.check('MioHere T9', 'MioHere-0.5.6', language: 'fi'))!.notes,
      'Suomenkieliset julkaisutiedot',
    );
    expect(
      (await s.check('MioHere T9', 'MioHere-0.5.6', language: 'en'))!.notes,
      'English release notes',
    );
  });
  test('same or older versions never offer a downgrade', () async {
    expect(
      await server([release()]).check('MioHere T9', 'MioHere-0.5.7'),
      isNull,
    );
    expect(
      await server([release()]).check('MioHere T9', 'MioHere-0.6.0'),
      isNull,
    );
  });
  test('downloaded package is verified against catalog and hardware', () async {
    final s = server([release()]);
    final r = (await s.check('MioHere T9', 'MioHere-0.5.6'))!;
    expect((await s.download(r, 'MioHere T9')).version, 'MioHere-0.5.7');
    await expectLater(s.download(r, 'MioHere Card'), throwsFormatException);
  });
  test('reject external or non-HTTPS download locations', () async {
    for (final url in [
      'https://other.example/radio.zip',
      'http://updates.example/radio.zip',
      'https://user@updates.example/radio.zip',
    ]) {
      await expectLater(
        server([release(url: url)]).check('MioHere T9', 'MioHere-0.5.6'),
        throwsFormatException,
      );
    }
  });
  test('reject tampered downloads before parsing or transferring', () async {
    final bad = Uint8List.fromList(zip)..[zip.length - 1] ^= 1;
    final s = server([release()], download: bad);
    final r = (await s.check('MioHere T9', 'MioHere-0.5.6'))!;
    await expectLater(s.download(r, 'MioHere T9'), throwsFormatException);
  });
  test('reject package version different from catalog', () async {
    final s = server([release(version: 'MioHere-0.5.8')]);
    final r = (await s.check('MioHere T9', 'MioHere-0.5.6'))!;
    await expectLater(s.download(r, 'MioHere T9'), throwsFormatException);
  });
  test('reject oversized catalog declaration', () async {
    await expectLater(
      server([
        {...release(), 'size': 3 * 1024 * 1024},
      ]).check('MioHere T9', 'MioHere-0.5.6'),
      throwsFormatException,
    );
  });
}
