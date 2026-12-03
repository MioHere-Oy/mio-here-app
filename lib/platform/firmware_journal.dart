import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../application/firmware_update.dart';
import '../protocol/firmware.dart';
import 'firmware_server.dart';

class PendingFirmware {
  const PendingFirmware(this.target, this.release, this.image);
  final UpdateTarget target;
  final FirmwareRelease release;
  final FirmwareImage image;
}

/// A single atomic record: never persist a target separately from its package.
class FirmwareJournal {
  FirmwareJournal(this.directory, this.endpoint);
  final Directory directory;
  final String endpoint;
  File get _file => File('${directory.path}/pending-firmware.json');

  Future<void> save(PendingFirmware pending) async {
    final r = pending.release, recovery = r.recovery;
    final data = {
      'schema': 1,
      'endpoint': endpoint,
      'target': {
        'id': pending.target.id,
        'hardware': pending.target.hardware,
        'public_key': pending.target.publicKey,
      },
      'package': base64Encode(pending.image.zip),
      'release': {
        'board': r.board,
        'version': r.version,
        'url': r.url.toString(),
        'size': r.size,
        'sha256': r.sha256,
        'notes': r.notes,
        if (recovery != null)
          'recovery': {
            'url': recovery.url.toString(),
            'size': recovery.size,
            'sha256': recovery.sha256,
            'drive_label': recovery.driveLabel,
          },
      },
    };
    await directory.create(recursive: true);
    final temp = File('${_file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(_file.path);
  }

  Future<PendingFirmware?> load() async {
    if (!await _file.exists()) return null;
    if (await _file.length() > 4 * 1024 * 1024) {
      throw const FormatException('Invalid saved firmware update');
    }
    final raw = jsonDecode(await _file.readAsString());
    if (raw is! Map ||
        raw['schema'] != 1 ||
        raw['endpoint'] != endpoint ||
        raw['package'] is! String ||
        raw['target'] is! Map ||
        raw['release'] is! Map) {
      throw const FormatException('Invalid saved firmware update');
    }
    final t = raw['target'] as Map;
    if (t['id'] is! String ||
        (t['id'] as String).isEmpty ||
        (t['id'] as String).length > 128 ||
        t['hardware'] is! String ||
        t['public_key'] is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(t['public_key'])) {
      throw const FormatException('Invalid saved radio identity');
    }
    final target = (
      id: t['id'] as String,
      hardware: t['hardware'] as String,
      publicKey: t['public_key'] as String,
    );
    final zip = base64Decode(raw['package']);
    final server = FirmwareServer(
      url: endpoint,
      fetch: (url, {required maxBytes}) async {
        final bytes = url == endpoint
            ? utf8.encode(
                jsonEncode({
                  'type': 'miohere.firmware-catalog',
                  'schema': 1,
                  'releases': [raw['release']],
                }),
              )
            : zip;
        if (bytes.length > maxBytes) {
          throw const FormatException('Invalid saved firmware size');
        }
        return Uint8List.fromList(bytes);
      },
    );
    final release = await server.check(target.hardware, 'MioHere-0.0.0');
    if (release == null) {
      throw const FormatException('Invalid saved firmware target');
    }
    final image = await server.download(release, target.hardware);
    return PendingFirmware(target, release, image);
  }

  Future<void> clear() async {
    if (await _file.exists()) await _file.delete();
  }
}
