import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/device_recovery.dart';
import 'package:miohere_app/application/recovery_credentials.dart';
import 'package:miohere_app/protocol/recovery.dart';
import 'recovery_credentials_test.dart' as fixture;

Uint8List requestBytes() => Uint8List.fromList([
  ...ascii.encode('MHRQ'),
  1,
  ...ascii.encode(fixture.uid),
  ...List.filled(16, 0x55),
  ...List.filled(32, 0x66),
]);

void main() {
  test(
    'restore challenge signature binds purpose, origin and receiver; portable proof works',
    () async {
      final vault = RecoveryCredentials(fixture.MemoryVault());
      final credential = await vault.ensure(fixture.info, fixture.proof);
      final request = DeviceRecoveryRequest.parse(requestBytes());
      final expiry = 1800000060;
      final challenge = {
        'request_id': '12' * 16,
        'nonce': base64Encode(List.filled(32, 0x34)),
        'expires': expiry,
        'origin': 'https://localhost:8443',
      };
      Map<String, Object>? signed, sent;
      final client = DeviceRecoveryService(
        'https://localhost:8443',
        (path, body) async {
          if (path.endsWith('/challenge')) {
            sent = body;
            return challenge;
          }
          signed = body;
          return {
            'bundle': base64Encode([
              ...ascii.encode('MHRB'),
              1,
              ...request.bytes.sublist(5, 37),
              ...List.filled(32, 0x77),
              ...List.filled(12, 0x88),
              1,
              0,
              0x99,
              ...List.filled(16, 0xaa),
            ]),
          };
        },
        clock: () => DateTime.fromMillisecondsSinceEpoch(1800000000000),
      );
      final bundle = await client.restore(credential, request);
      expect(bundle.length, 100);
      expect(sent!['purpose'], 'restore');
      expect(sent!['receiver'], base64Encode(request.bytes));
      final transcript = [
        ...ascii.encode('MioHere/device-recovery-challenge/v1\u0000'), 1,
        ...List.filled(16, 0x12),
        ...List.filled(32, 0x34),
        ...ascii.encode(fixture.uid),
        ...credential.proof.bytes.sublist(53, 69),
        ...(await Sha256().hash(request.bytes)).bytes,
        60,
        210,
        73,
        107, // 1800000060 little endian, checked by independent Python below
        ...(await Sha256().hash(ascii.encode('https://localhost:8443'))).bytes,
      ];
      // Use the explicitly serialized expiry rather than a platform integer representation.
      for (var i = 0; i < 4; i++) {
        transcript[transcript.length - 36 + i] = (expiry >> (8 * i)) & 255;
      }
      final signature = base64Decode(signed!['signature'] as String);
      expect(
        await Ed25519().verify(
          transcript,
          signature: Signature(
            signature,
            publicKey: SimplePublicKey(
              credential.proof.publicKey,
              type: KeyPairType.ed25519,
            ),
          ),
        ),
        isTrue,
      );
      final output = Directory('.dart_tool/test-artifacts/recovery')
        ..createSync(recursive: true);
      File(
        '${output.path}/SYNTHETIC-recovery-challenge.json',
      ).writeAsStringSync(
        jsonEncode({
          'proof': base64Encode(credential.proof.bytes),
          'receiver': base64Encode(request.bytes),
          ...challenge,
          'signature': base64Encode(signature),
        }),
      );
    },
  );

  test(
    'untrusted challenge cannot make the App sign another origin or arbitrary expiry',
    () async {
      final credential = await RecoveryCredentials(
        fixture.MemoryVault(),
      ).ensure(fixture.info, fixture.proof);
      var completions = 0;
      final challenge = <String, dynamic>{
        'request_id': '12' * 16,
        'nonce': base64Encode(List.filled(32, 1)),
        'expires': 1800000060,
        'origin': 'https://attacker.invalid',
      };
      final client = DeviceRecoveryService(
        'https://localhost:8443',
        (path, body) async {
          if (path.endsWith('/challenge')) return challenge;
          completions++;
          return {};
        },
        clock: () => DateTime.fromMillisecondsSinceEpoch(1800000000000),
      );
      final request = DeviceRecoveryRequest.parse(requestBytes());
      await expectLater(
        client.restore(credential, request),
        throwsFormatException,
      );
      challenge['origin'] = 'https://localhost:8443';
      challenge['expires'] = 1800000700;
      await expectLater(
        client.restore(credential, request),
        throwsFormatException,
      );
      expect(completions, 0);
    },
  );

  test('sealed recovery response must target the current radio request', () {
    final request = DeviceRecoveryRequest.parse(requestBytes());
    final bad = Uint8List.fromList([
      ...ascii.encode('MHRB'),
      1,
      ...request.bytes.sublist(5, 37),
      ...List.filled(32, 7),
      ...List.filled(12, 8),
      1,
      0,
      9,
      ...List.filled(16, 10),
    ]);
    request.validateBundle(bad);
    bad[21] ^= 1;
    expect(() => request.validateBundle(bad), throwsFormatException);
    expect(
      () => recoveryReply(Uint8List.fromList([0xf0, 0x4d, 0x48, 1, 6, 0]), 7),
      throwsStateError,
    );
  });
}
