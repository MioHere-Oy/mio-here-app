import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../protocol/firmware.dart';
import 'directory.dart';

typedef FirmwareFetch =
    Future<Uint8List> Function(String url, {required int maxBytes});

class FirmwareRecovery {
  const FirmwareRecovery(this.url, this.size, this.sha256, this.driveLabel);
  final Uri url;
  final int size;
  final String sha256, driveLabel;
}

class FirmwareRelease {
  const FirmwareRelease(
    this.board,
    this.version,
    this.url,
    this.size,
    this.sha256,
    this.notes, {
    this.recovery,
  });
  final String board, version, sha256, notes;
  final Uri url;
  final int size;
  final FirmwareRecovery? recovery;
}

class FirmwareServer {
  FirmwareServer({String? url, FirmwareFetch? fetch})
    : url = url ?? const String.fromEnvironment('MIOHERE_FIRMWARE_URL'),
      fetch = fetch ?? fetchHttpsBytes;
  final String url;
  final FirmwareFetch fetch;

  static List<int>? _version(String version) {
    final match = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(version);
    return match == null
        ? null
        : [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
  }

  static int compare(String a, String b) {
    final left = _version(a), right = _version(b);
    if (left == null || right == null) {
      throw const FormatException('Unsupported firmware version');
    }
    for (var i = 0; i < 3; i++) {
      final result = left[i].compareTo(right[i]);
      if (result != 0) return result;
    }
    return 0;
  }

  Future<FirmwareRelease?> check(
    String hardware,
    String currentVersion, {
    String language = 'en',
  }) async {
    if (url.isEmpty) throw StateError('Firmware update server is unavailable');
    final endpoint = Uri.parse(url);
    if (endpoint.scheme != 'https' ||
        endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty) {
      throw const FormatException('Invalid firmware server');
    }
    final document = jsonDecode(
      utf8.decode(await fetch(url, maxBytes: 64 * 1024)),
    );
    if (document is! Map ||
        document['type'] != 'miohere.firmware-catalog' ||
        document['schema'] != 1 ||
        document['releases'] is! List) {
      throw const FormatException('Invalid firmware catalog');
    }
    FirmwareRelease? latest;
    for (final entry in document['releases'] as List) {
      if (entry is! Map) {
        throw const FormatException('Invalid firmware release');
      }
      final board = entry['board'];
      if (FirmwareImage.boards[board] != hardware) continue;
      final version = entry['version'],
          size = entry['size'],
          digest = entry['sha256'];
      final path = entry['url'];
      final rawNotes = entry['notes'] ?? '';
      final String notes;
      if (rawNotes is String) {
        notes = rawNotes;
      } else if (rawNotes is Map &&
          rawNotes.values.every((v) => v is String && v.length <= 4000)) {
        notes = (rawNotes[language] ?? rawNotes['en'] ?? '') as String;
      } else {
        throw const FormatException('Invalid release notes');
      }
      if (board is! String ||
          version is! String ||
          _version(version) == null ||
          size is! int ||
          size <= 0 ||
          size > FirmwareImage.maxZipSize ||
          digest is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
          path is! String ||
          notes.length > 4000) {
        throw const FormatException('Invalid firmware release');
      }
      // A shared BLE name does not make legacy radios keyboard devices.
      if (board == 'miohere_t9' && compare(version, 'MioHere-0.11.1') > 0) {
        continue;
      }
      final download = endpoint.resolve(path);
      if (download.origin != endpoint.origin ||
          download.scheme != 'https' ||
          download.userInfo.isNotEmpty ||
          download.fragment.isNotEmpty) {
        throw const FormatException('Invalid firmware download location');
      }
      FirmwareRecovery? recovery;
      if (entry['recovery'] case final Map raw) {
        final path = raw['url'],
            length = raw['size'],
            checksum = raw['sha256'],
            label = raw['drive_label'];
        if (path is! String ||
            length is! int ||
            length <= 0 ||
            length > FirmwareImage.maxZipSize ||
            checksum is! String ||
            !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum) ||
            label is! String ||
            !RegExp(r'^[A-Z0-9_-]{1,32}$').hasMatch(label)) {
          throw const FormatException('Invalid recovery metadata');
        }
        final uri = endpoint.resolve(path);
        if (uri.origin != endpoint.origin ||
            uri.scheme != 'https' ||
            uri.userInfo.isNotEmpty ||
            uri.fragment.isNotEmpty) {
          throw const FormatException('Invalid recovery download location');
        }
        recovery = FirmwareRecovery(uri, length, checksum, label);
      }
      if (compare(version, currentVersion) > 0 &&
          (latest == null || compare(version, latest.version) > 0)) {
        latest = FirmwareRelease(
          board,
          version,
          download,
          size,
          digest,
          notes,
          recovery: recovery,
        );
      }
    }
    return latest;
  }

  Future<FirmwareImage> download(
    FirmwareRelease release,
    String hardware,
  ) async {
    final bytes = await fetch(release.url.toString(), maxBytes: release.size);
    if (bytes.length != release.size ||
        sha256.convert(bytes).toString() != release.sha256) {
      throw const FormatException('Firmware download checksum mismatch');
    }
    final image = FirmwareImage.parse(bytes);
    image.checkHardware(hardware);
    if (image.board != release.board || image.version != release.version) {
      throw const FormatException(
        'Firmware package does not match the release',
      );
    }
    return image;
  }

  Future<Uint8List> downloadRecovery(
    FirmwareRelease release,
    FirmwareImage image,
  ) async {
    final recovery = release.recovery;
    if (recovery == null) {
      throw StateError('USB recovery is not available for this radio');
    }
    final bytes = await fetch(recovery.url.toString(), maxBytes: recovery.size);
    if (bytes.length != recovery.size ||
        sha256.convert(bytes).toString() != recovery.sha256) {
      throw const FormatException('Recovery download checksum mismatch');
    }
    if (image.board != release.board || image.version != release.version) {
      throw const FormatException('Wrong recovery target');
    }
    verifyRecoveryUf2(bytes, image);
    return bytes;
  }
}
