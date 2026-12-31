import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';

/// Board metadata prevents accidental cross-flashing. Hashes detect corruption;
/// they do not authenticate the publisher of a locally selected package.
class FirmwareImage {
  FirmwareImage._(
    this.zip,
    this.board,
    this.hardware,
    this.version,
    this.size,
    this.digest,
  );

  final Uint8List zip;
  final String board;
  final String hardware;
  final String version;
  final int size;
  final String digest;
  static const maxZipSize = 2 * 1024 * 1024;
  static const appStart = 0x26000;
  // CC000..D3FFF is reserved for issuance records in the migrated firmware.
  static const appLimit = 0xCC000;
  static const boards = {
    'miohere_t9': 'MioHere T9',
    'miohere_t9_keyboard': 'MioHere T9 Keyboard',
    'lilygo_t_echo': 'LilyGo T-Echo',
    'miohere_card': 'MioHere Card',
  };

  factory FirmwareImage.parse(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxZipSize) {
      throw const FormatException(
        'Firmware ZIP must be between 1 byte and 2 MiB',
      );
    }
    try {
      final archive = ZipDecoder().decodeBytes(bytes, verify: true);
      const names = {
        'manifest.json',
        'firmware.bin',
        'firmware.dat',
        'miohere.json',
      };
      if (archive.length != names.length ||
          archive.files.map((f) => f.name).toSet().length != names.length ||
          archive.files.any(
            (f) =>
                !f.isFile ||
                !names.contains(f.name) ||
                f.size > appLimit - appStart,
          )) {
        throw const FormatException(
          'Select an MioHere application-only OTA ZIP',
        );
      }
      Uint8List read(String name) => archive.findFile(name)!.content;
      final metadata = jsonDecode(utf8.decode(read('miohere.json'))) as Map;
      final board = metadata['board'];
      final hardware = boards[board];
      final version = metadata['version'];
      if (metadata['schema'] != 1 ||
          hardware == null ||
          metadata['hardware'] != hardware ||
          version is! String ||
          version.isEmpty ||
          version.length > 80 ||
          metadata['application_start'] != appStart) {
        throw const FormatException('Unsupported firmware board or metadata');
      }
      final manifest = jsonDecode(utf8.decode(read('manifest.json'))) as Map;
      final application = manifest['manifest'] as Map;
      if (application.length != 2 ||
          application['application'] is! Map ||
          application['dfu_version'] != 0.5) {
        throw const FormatException(
          'Only Legacy DFU application updates are supported',
        );
      }
      final entry = application['application'] as Map;
      if (entry['bin_file'] != 'firmware.bin' ||
          entry['dat_file'] != 'firmware.dat') {
        throw const FormatException('Invalid DFU file references');
      }
      final binary = read('firmware.bin');
      final init = read('firmware.dat');
      final digest = sha256.convert(binary).toString();
      if (binary.length < 8 ||
          binary.length > appLimit - appStart ||
          binary.length % 4 != 0 ||
          metadata['application_size'] != binary.length ||
          metadata['sha256'] != digest) {
        throw const FormatException('Firmware size or SHA-256 does not match');
      }
      // Both T9 models share the bootloader family. Reject accidental
      // re-labelling even if the binary digest and DFU CRC are correct.
      final applicationBytes = latin1.decode(binary);
      final keyboard = applicationBytes.contains('MioHere T9 Keyboard\x00');
      if (keyboard != (board == 'miohere_t9_keyboard') ||
          (keyboard && applicationBytes.contains('MioHere Card\x00'))) {
        throw const FormatException(
          'Firmware board does not match the application',
        );
      }
      final card = applicationBytes.contains('MioHere Card\x00');
      if (card != (board == 'miohere_card')) {
        throw const FormatException(
          'Card hardware does not match the application',
        );
      }
      if (keyboard || card) {
        final compiled = RegExp(
          r'(?<![A-Za-z0-9-])MioHere-\d+\.\d+\.\d+\x00',
        ).allMatches(applicationBytes).map((match) => match.group(0)).toSet();
        if (compiled.length != 1 || !compiled.contains('$version\x00')) {
          throw const FormatException('Firmware version mismatch');
        }
      }
      // Preserve the legacy archive path, but do not install a new production
      // image without the matching USB identity and readback receipt markers.
      final parts = RegExp(
        r'^MioHere-(\d+)\.(\d+)\.(\d+)$',
      ).firstMatch(version);
      if (parts != null &&
          (int.parse(parts[1]!) > 0 ||
              int.parse(parts[2]!) > 11 ||
              (int.parse(parts[2]!) == 11 && int.parse(parts[3]!) >= 2))) {
        if (board == 'miohere_t9') {
          throw const FormatException('Unsupported legacy T9 release');
        }
        if (keyboard || card) {
          const cardId = ',"board":"miohere_card","receipt_schema":1';
          const keyboardId =
              ',"board":"miohere_t9","variant":"keyboard","receipt_schema":1';
          if (!applicationBytes.contains(keyboard ? keyboardId : cardId) ||
              applicationBytes.contains(keyboard ? cardId : keyboardId) ||
              !const [
                'maintenance.identify.json',
                'maintenance.status.json',
                'maintenance.receipt.json',
                '"manifest_hash"',
                '"payload_hash"',
                'STORAGE_MISMATCH',
                'READBACK_FAILED',
              ].every(applicationBytes.contains)) {
            throw const FormatException('Missing USB receipt support');
          }
        }
      }
      final vectors = ByteData.sublistView(binary);
      final stack = vectors.getUint32(0, Endian.little);
      final reset = vectors.getUint32(4, Endian.little);
      if (stack < 0x20000000 ||
          stack > 0x20040000 ||
          stack % 8 != 0 ||
          reset.isEven ||
          reset < appStart ||
          reset >= appStart + binary.length) {
        throw const FormatException('Invalid nRF52840 application vectors');
      }
      // Adafruit/nrfutil Legacy init packet: device, revision, version,
      // SoftDevice count/list, followed by the application CRC16.
      if (init.length != 14) {
        throw const FormatException('Invalid DFU init packet');
      }
      final data = ByteData.sublistView(init);
      if (data.getUint16(0, Endian.little) != 82 ||
          data.getUint16(8, Endian.little) != 1 ||
          data.getUint16(10, Endian.little) != 0xB6 ||
          data.getUint16(12, Endian.little) != firmwareCrc16(binary)) {
        throw const FormatException(
          'Firmware CRC or SoftDevice requirement does not match',
        );
      }
      return FirmwareImage._(
        Uint8List.fromList(bytes),
        board as String,
        hardware,
        version,
        binary.length,
        digest,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('Invalid MioHere OTA ZIP');
    }
  }

  void checkHardware(String actual) {
    if (actual.trim().toLowerCase() != hardware.toLowerCase()) {
      throw FormatException(
        'This package is for $hardware; connected radio reports $actual',
      );
    }
  }
}

int firmwareCrc16(List<int> bytes) {
  var crc = 0xFFFF;
  for (final byte in bytes) {
    crc = ((crc >> 8) | (crc << 8)) & 0xFFFF;
    crc ^= byte;
    crc ^= (crc & 0xFF) >> 4;
    crc ^= (crc << 12) & 0xFFFF;
    crc ^= ((crc & 0xFF) << 5) & 0xFFFF;
  }
  return crc;
}

/// USB recovery is also application-only and must reproduce the verified image.
void verifyRecoveryUf2(Uint8List bytes, FirmwareImage image) {
  const families = {
    'miohere_t9': 0x239a0029,
    'miohere_t9_keyboard': 0x239a0029,
    'lilygo_t_echo': 0xada52840,
  };
  final family = families[image.board];
  if (family == null ||
      bytes.isEmpty ||
      bytes.length > FirmwareImage.maxZipSize ||
      bytes.length % 512 != 0) {
    throw const FormatException('Unsupported USB recovery file');
  }
  final count = bytes.length ~/ 512;
  final payload = BytesBuilder(copy: false);
  for (var i = 0; i < count; i++) {
    final block = ByteData.sublistView(bytes, i * 512, (i + 1) * 512);
    if (block.getUint32(0, Endian.little) != 0x0a324655 ||
        block.getUint32(4, Endian.little) != 0x9e5d5157 ||
        block.getUint32(508, Endian.little) != 0x0ab16f30 ||
        block.getUint32(8, Endian.little) != 0x2000 ||
        block.getUint32(12, Endian.little) !=
            FirmwareImage.appStart + i * 256 ||
        block.getUint32(16, Endian.little) != 256 ||
        block.getUint32(20, Endian.little) != i ||
        block.getUint32(24, Endian.little) != count ||
        block.getUint32(28, Endian.little) != family ||
        FirmwareImage.appStart + (i + 1) * 256 > FirmwareImage.appLimit) {
      throw const FormatException('Invalid application-only recovery file');
    }
    payload.add(bytes.sublist(i * 512 + 32, i * 512 + 288));
  }
  final data = payload.takeBytes();
  if (data.length < image.size ||
      data.length - image.size >= 256 ||
      data.skip(image.size).any((b) => b != 255) ||
      sha256.convert(data.sublist(0, image.size)).toString() != image.digest) {
    throw const FormatException(
      'Recovery file does not match the firmware image',
    );
  }
}
