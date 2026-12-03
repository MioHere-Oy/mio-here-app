import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/directory.dart';
import 'package:miohere_app/platform/firmware_server.dart';
import 'package:miohere_app/protocol/institutions.dart';

// Public release configuration only. No credentials, trust overrides or radio writes.
void main() {
  final path = Platform.environment['MIOHERE_SERVICE_CONFIG_FILE'];
  Map<String, dynamic> configuration() =>
      jsonDecode(File(path!).readAsStringSync()) as Map<String, dynamic>;

  test(
    'deployed HTTPS catalog supplies valid newer packages for both boards',
    () async {
      final config = configuration();
      final server = FirmwareServer(
        url: config['MIOHERE_FIRMWARE_URL'] as String,
      );
      for (final hardware in ['MioHere T9', 'MioHere Card']) {
        final release = await server.check(hardware, 'MioHere-0.10.0');
        expect(
          release,
          isNotNull,
          reason: 'A real newer release is needed for $hardware',
        );
        final image = await server.download(release!, hardware);
        expect(
          FirmwareServer.compare(image.version, 'MioHere-0.10.0'),
          greaterThan(0),
        );
        expect(image.version, release.version);
        expect(release.notes, isNotEmpty);
        expect(
          latin1.decode(
            ZipDecoder()
                .decodeBytes(image.zip)
                .findFile('firmware.bin')!
                .content,
          ),
          contains('${release.version}\u0000'),
        );
      }
    },
    skip: path == null
        ? 'Set MIOHERE_SERVICE_CONFIG_FILE after public HTTPS deployment'
        : false,
  );

  test(
    'deployed subscription directory validates with release public anchors',
    () async {
      final config = configuration();
      final encoded = config['MIOHERE_ISSUER_KEYS'];
      final keys = Map<String, String>.from(
        (encoded is String ? jsonDecode(encoded) : encoded) as Map,
      );
      expect(
        keys,
        isNotEmpty,
        reason:
            'Release identity verification requires actual public trust anchors',
      );
      final source = await fetchDirectory(
        config['MIOHERE_DIRECTORY_URL'] as String,
      );
      final entries = await Institution.importMaterial(
        source,
        authority: SubscriptionAuthority(keys),
      );
      expect(entries, isNotEmpty);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(
        entries.any(
          (entry) =>
              entry.identity.proof == IdentityProof.miohere &&
              entry.identity.validAt(now) &&
              now >= entry.identity.issuerStart &&
              now <= entry.identity.issuerEnd &&
              entry.description.isNotEmpty,
        ),
        isTrue,
        reason:
            'A usable verified channel with an introduction must be available',
      );
    },
    skip: path == null
        ? 'Set MIOHERE_SERVICE_CONFIG_FILE after public subscription deployment'
        : false,
  );
}
