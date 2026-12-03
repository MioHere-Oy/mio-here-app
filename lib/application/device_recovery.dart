import 'dart:convert';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../protocol/recovery.dart';
import '../protocol/wire.dart';
import 'recovery_credentials.dart';

typedef RecoveryPost =
    Future<Map<String, dynamic>> Function(
      String path,
      Map<String, Object> body,
    );

class DeviceRecoveryService {
  DeviceRecoveryService(this.origin, this.post, {DateTime Function()? clock})
    : clock = clock ?? DateTime.now;
  final String origin;
  final RecoveryPost post;
  final DateTime Function() clock;

  Future<Map<String, dynamic>> _authorize(
    RecoveryCredential credential,
    String purpose,
    Uint8List receiver,
  ) async {
    final challenge = await post('/recovery/challenge', {
      'proof': base64Encode(credential.proof.bytes),
      'purpose': purpose,
      'receiver': base64Encode(receiver),
    });
    final id = challenge['request_id'], expiry = challenge['expires'];
    final now = clock().millisecondsSinceEpoch ~/ 1000;
    if (id is! String ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
        expiry is! int ||
        expiry < now ||
        expiry > now + 65 ||
        challenge['origin'] != origin ||
        challenge['nonce'] is! String) {
      throw const FormatException('Invalid recovery service challenge');
    }
    final nonce = base64Decode(challenge['nonce'] as String);
    if (nonce.length != 32) {
      throw const FormatException('Invalid recovery service challenge');
    }
    final receiverHash = (await Sha256().hash(receiver)).bytes;
    final originHash = (await Sha256().hash(ascii.encode(origin))).bytes;
    final transcript = [
      ...ascii.encode('MioHere/device-recovery-challenge/v1\u0000'),
      purpose == 'restore' ? 1 : 2,
      ...fromHex(id),
      ...nonce,
      ...ascii.encode(credential.proof.hardwareUid),
      ...fromHex(credential.proof.credentialId),
      ...receiverHash,
      ...uint32(expiry),
      ...originHash,
    ];
    return post('/recovery/$purpose', {
      'request_id': id,
      'signature': base64Encode(await credential.sign(transcript)),
    });
  }

  Future<Uint8List> restore(
    RecoveryCredential credential,
    DeviceRecoveryRequest request,
  ) async {
    if (request.hardwareUid != credential.proof.hardwareUid) {
      throw StateError('Choose a recovery credential for this radio');
    }
    final response = await _authorize(credential, 'restore', request.bytes);
    if (response['bundle'] is! String ||
        (response['bundle'] as String).length > 1400) {
      throw const FormatException('Invalid recovery service response');
    }
    final bundle = base64Decode(response['bundle'] as String);
    request.validateBundle(bundle);
    return bundle;
  }

  Future<void> revoke(RecoveryCredential credential) async {
    final response = await _authorize(credential, 'revoke', Uint8List(0));
    if (response['revoked'] != true) {
      throw StateError(
        'The recovery credential could not be revoked. Try again.',
      );
    }
  }
}
