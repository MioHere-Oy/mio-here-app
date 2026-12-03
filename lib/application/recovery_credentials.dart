import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';
import '../protocol/issuance.dart';
import '../protocol/wire.dart';
part 'recovery_file.dart';

Object? _recoveryJson(String text) {
  try {
    return jsonDecode(text);
  } on FormatException {
    throw const FormatException('Invalid recovery credential data');
  }
}

Uint8List _recoveryBase64(String text) {
  try {
    return base64Decode(text);
  } on FormatException {
    throw const FormatException('Invalid recovery credential encoding');
  }
}

abstract interface class RecoveryVault {
  Future<String?> read();
  Future<void> write(String value);
}

typedef EnrollRecovery =
    Future<Uint8List> Function(Uint8List publicKey, Uint8List credentialId);

class RecoveryProof {
  RecoveryProof._(
    this.bytes,
    this.hardwareUid,
    this.deviceId,
    this.publicKey,
    this.credentialId,
    this.deviceVersion,
  );
  final Uint8List bytes, publicKey;
  final String hardwareUid, deviceId, credentialId;
  final int deviceVersion;
  factory RecoveryProof.parse(Uint8List bytes) {
    if (bytes.length < 107 ||
        bytes.length > 169 ||
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'MHRC' ||
        bytes[4] != 1 ||
        bytes[73] < 1 ||
        bytes[73] > 63 ||
        bytes.length != 106 + bytes[73]) {
      throw const FormatException('Invalid device recovery credential');
    }
    final uid = ascii.decode(bytes.sublist(5, 21));
    final name = ascii.decode(bytes.sublist(74, 74 + bytes[73]));
    if (!RegExp(r'^[A-F0-9]{16}$').hasMatch(uid) ||
        !isMioHereDeviceId(name) ||
        read32(bytes, 69) == 0) {
      throw const FormatException('Invalid recovery identity');
    }
    return RecoveryProof._(
      Uint8List.fromList(bytes),
      uid,
      name,
      bytes.sublist(21, 53),
      hex(bytes.sublist(53, 69)),
      read32(bytes, 69),
    );
  }
}

class RecoveryCredential {
  RecoveryCredential._(this.proof, this._seed, this.createdAt);
  final RecoveryProof proof;
  final Uint8List _seed;
  final int createdAt;
  Future<Uint8List> sign(List<int> message) async {
    final pair = await Ed25519().newKeyPairFromSeed(_seed);
    try {
      return Uint8List.fromList(
        (await Ed25519().sign(message, keyPair: pair)).bytes,
      );
    } finally {
      pair.destroy();
    }
  }

  Map<String, Object> _toJson() => {
    'schema': 1,
    'proof': base64Encode(proof.bytes),
    'seed': base64Encode(_seed),
    'created_at': createdAt,
  };
  static Future<RecoveryCredential> _parse(Object? raw) async {
    if (raw is! Map ||
        raw['schema'] != 1 ||
        raw['proof'] is! String ||
        raw['seed'] is! String ||
        raw['created_at'] is! int ||
        raw['created_at'] <= 0) {
      throw const FormatException('Invalid device recovery credential');
    }
    final proof = RecoveryProof.parse(_recoveryBase64(raw['proof'] as String));
    final seed = _recoveryBase64(raw['seed'] as String);
    if (seed.length != 32) throw const FormatException('Invalid recovery key');
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    try {
      if (hex((await pair.extractPublicKey()).bytes) != hex(proof.publicKey)) {
        throw const FormatException(
          'Recovery credential key does not match its proof',
        );
      }
    } finally {
      pair.destroy();
    }
    return RecoveryCredential._(proof, seed, raw['created_at'] as int);
  }
}

class RecoveryCredentials {
  RecoveryCredentials(this.vault);
  final RecoveryVault vault;
  Future<void> _tail = Future.value();
  Future<T> _locked<T>(Future<T> Function() operation) {
    final work = _tail.then((_) => operation());
    _tail = work.then<void>((_) {}, onError: (Object _) {});
    return work;
  }

  Future<Map<String, RecoveryCredential>> _load() async {
    final raw = await vault.read();
    if (raw == null) return {};
    if (raw.length > 1024 * 1024) {
      throw const FormatException('Recovery vault exceeds its size limit');
    }
    final data = _recoveryJson(raw);
    if (data is! Map || data['schema'] != 1 || data['credentials'] is! List) {
      throw const FormatException('Invalid recovery vault');
    }
    final result = <String, RecoveryCredential>{};
    for (final item in data['credentials'] as List) {
      final value = await RecoveryCredential._parse(item);
      if (result.containsKey(value.proof.hardwareUid)) {
        throw const FormatException('Duplicate recovery identity');
      }
      result[value.proof.hardwareUid] = value;
    }
    return result;
  }

  Future<void> _save(Map<String, RecoveryCredential> entries) => vault.write(
    jsonEncode({
      'schema': 1,
      'credentials': entries.values.map((c) => c._toJson()).toList(),
    }),
  );
  Future<List<RecoveryCredential>> list() =>
      _locked(() async => (await _load()).values.toList());
  Future<RecoveryCredential?> find(String uid) =>
      _locked(() async => (await _load())[uid]);
  Future<RecoveryCredential> ensure(
    DeviceIssuance info,
    EnrollRecovery enroll,
  ) => _locked(() async {
    if (!isMioHereDeviceId(info.deviceId)) {
      throw const FormatException('Invalid MioHere device identity');
    }
    if (!info.ready) {
      throw StateError(
        'Restore the device issuance information before saving a recovery credential',
      );
    }
    final entries = await _load();
    final existing = entries[info.hardwareUid];
    if (existing != null) {
      if (existing.proof.deviceId != info.deviceId) {
        throw StateError(
          'Saved recovery credential belongs to a different issuance',
        );
      }
      return existing;
    }
    final random = Random.secure();
    final seed = Uint8List.fromList(
      List.generate(32, (_) => random.nextInt(256)),
    );
    final id = Uint8List.fromList(
      List.generate(16, (_) => random.nextInt(256)),
    );
    final pair = await Ed25519().newKeyPairFromSeed(seed);
    final public = Uint8List.fromList((await pair.extractPublicKey()).bytes);
    pair.destroy();
    final proof = RecoveryProof.parse(await enroll(public, id));
    if (proof.hardwareUid != info.hardwareUid ||
        proof.deviceId != info.deviceId ||
        proof.deviceVersion != info.deviceVersion ||
        proof.credentialId != hex(id) ||
        hex(proof.publicKey) != hex(public)) {
      throw StateError(
        'The radio returned a recovery credential for a different request',
      );
    }
    final credential = RecoveryCredential._(
      proof,
      seed,
      DateTime.now().millisecondsSinceEpoch,
    );
    entries[proof.hardwareUid] = credential;
    await _save(entries);
    return credential;
  });
  Future<void> importCredential(
    RecoveryCredential value, {
    bool replace = false,
    bool replaceUnreadable = false,
  }) => _locked(() async {
    Map<String, RecoveryCredential> entries;
    try {
      entries = await _load();
    } catch (_) {
      if (!replaceUnreadable) rethrow;
      entries = {};
    }
    final old = entries[value.proof.hardwareUid];
    if (!replace &&
        old != null &&
        old.proof.credentialId != value.proof.credentialId) {
      throw StateError('Confirm replacement of the saved recovery credential');
    }
    entries[value.proof.hardwareUid] = value;
    await _save(entries);
  });
  Future<void> remove(String uid) => _locked(() async {
    final entries = await _load();
    entries.remove(uid);
    await _save(entries);
  });
}
