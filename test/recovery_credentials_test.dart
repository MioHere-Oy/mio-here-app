import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/recovery_credentials.dart';
import 'package:miohere_app/protocol/issuance.dart';
import 'package:miohere_app/protocol/wire.dart';

const uid = '0011223344556677';
const deviceId = 'MIOHERE-FI-2612-000001';
const info = DeviceIssuance(
  DeviceIssuanceState.ready,
  true,
  uid,
  deviceId,
  1,
  2,
  2,
  'test-fingerprint',
);
const password = 'TEST ONLY recovery passphrase';

class MemoryVault implements RecoveryVault {
  String? value;
  bool fail = false;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String next) async {
    if (fail) throw StateError('Test vault write failure');
    value = next;
  }
}

Future<Uint8List> proof(
  Uint8List public,
  Uint8List id, {
  String hardware = uid,
  String label = deviceId,
  int version = 2,
}) async {
  // Synthetic device seed, never production material.
  final data = [
    ...ascii.encode('MHRC'),
    1,
    ...ascii.encode(hardware),
    ...public,
    ...id,
    ...uint32(version),
    label.length,
    ...ascii.encode(label),
  ];
  final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKey(List.filled(32, 0x33)),
    nonce: ascii.encode(hardware),
    info: ascii.encode('MioHere/recovery-credential/v1'),
  );
  try {
    return Uint8List.fromList([
      ...data,
      ...(await Hmac.sha256().calculateMac(data, secretKey: key)).bytes,
    ]);
  } finally {
    key.destroy();
  }
}

void main() {
  test(
    'an unreadable vault is replaced only after explicit confirmation',
    () async {
      final credential = await RecoveryCredentials(
        MemoryVault(),
      ).ensure(info, proof);
      final backing = MemoryVault()..value = 'unreadable';
      final vault = RecoveryCredentials(backing);
      await expectLater(
        vault.importCredential(credential),
        throwsFormatException,
      );
      expect(backing.value, 'unreadable');
      await vault.importCredential(credential, replaceUnreadable: true);
      expect(
        (await vault.find(uid))!.proof.credentialId,
        credential.proof.credentialId,
      );
    },
  );
  test(
    'automatic local enrollment survives a new repository and signs a challenge',
    () async {
      final vault = MemoryVault(), manager = RecoveryCredentials(MemoryVault());
      expect(await manager.list(), isEmpty);
      final current = RecoveryCredentials(vault);
      var calls = 0;
      final saved = await current.ensure(info, (pub, id) {
        calls++;
        return proof(pub, id);
      });
      final again = await RecoveryCredentials(
        vault,
      ).ensure(info, (_, _) => throw StateError('Must not enroll twice'));
      expect(calls, 1);
      expect(again.proof.credentialId, saved.proof.credentialId);
      final challenge = utf8.encode('TEST ONLY server challenge');
      final signature = await again.sign(challenge);
      expect(
        await Ed25519().verify(
          challenge,
          signature: Signature(
            signature,
            publicKey: SimplePublicKey(
              again.proof.publicKey,
              type: KeyPairType.ed25519,
            ),
          ),
        ),
        isTrue,
      );
      final data = jsonDecode(vault.value!) as Map;
      data['credentials'][0]['seed'] = base64Encode(List.filled(32, 0xab));
      vault.value = jsonEncode(data);
      await expectLater(
        RecoveryCredentials(vault).list(),
        throwsFormatException,
      );
    },
  );
  test(
    'wrong-device proof and failed secure save do not create a success record',
    () async {
      final vault = MemoryVault(), manager = RecoveryCredentials(MemoryVault());
      await expectLater(
        manager.ensure(
          info,
          (pub, id) => proof(pub, id, hardware: '8899AABBCCDDEEFF'),
        ),
        throwsStateError,
      );
      expect(await manager.list(), isEmpty);
      vault.fail = true;
      final current = RecoveryCredentials(vault);
      await expectLater(current.ensure(info, proof), throwsStateError);
      expect(vault.value, isNull);
      vault.fail = false;
      expect((await current.ensure(info, proof)).proof.hardwareUid, uid);
    },
  );
  test(
    'encrypted recovery file moves the credential to a new vault and rejects damage',
    () async {
      final vault = MemoryVault();
      final saved = await RecoveryCredentials(vault).ensure(info, proof);
      final watch = Stopwatch()..start();
      final bytes = await RecoveryFile.export(saved, password);
      final encoded = utf8.decode(bytes);
      expect(encoded, isNot(contains(uid)));
      expect(encoded, isNot(contains(deviceId)));
      expect(
        encoded,
        isNot(
          contains(
            jsonDecode(vault.value!)['credentials'][0]['seed'] as String,
          ),
        ),
      );
      final imported = await RecoveryFile.import(bytes, password);
      final destination = MemoryVault();
      await RecoveryCredentials(destination).importCredential(imported);
      expect(
        (await RecoveryCredentials(destination).find(uid))!.proof.credentialId,
        saved.proof.credentialId,
      );
      expect(await imported.sign([1, 2, 3]), await saved.sign([1, 2, 3]));
      final wrongProfile = jsonDecode(encoded) as Map
        ..['kdf'] = 'argon2id-m1-t1';
      await expectLater(
        RecoveryFile.import(
          Uint8List.fromList(utf8.encode(jsonEncode(wrongProfile))),
          password,
        ),
        throwsFormatException,
      );
      await expectLater(
        RecoveryFile.import(bytes, 'INCORRECT recovery passphrase'),
        throwsFormatException,
      );
      final damaged = jsonDecode(encoded) as Map;
      final ciphertext = base64Decode(damaged['ciphertext'] as String)
        ..[0] ^= 1;
      damaged['ciphertext'] = base64Encode(ciphertext);
      await expectLater(
        RecoveryFile.import(
          Uint8List.fromList(utf8.encode(jsonEncode(damaged))),
          password,
        ),
        throwsFormatException,
      );
      final output = Directory('.dart_tool/test-artifacts/recovery')
        ..createSync(recursive: true);
      File(
        '${output.path}/SYNTHETIC-TEST-ONLY.miohere-recovery',
      ).writeAsBytesSync(bytes);
      File('${output.path}/recovery-file-test-timing.txt').writeAsStringSync(
        'Production Argon2id profile export + valid/wrong-password/tamper imports: ${watch.elapsedMilliseconds}ms\n',
      );
    },
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
