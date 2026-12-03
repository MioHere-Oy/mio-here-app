part of 'recovery_credentials.dart';

/// Fixed, bounded profile. Imported files cannot request weak or unbounded KDF
/// parameters. UI operations use a worker isolate so password derivation does
/// not stop the live BLE receiver/lease on the main isolate.
class RecoveryFile {
  static const maxBytes = 16384;
  static const _profile = 'argon2id-v19-m65536-t3-p1';
  static const _type = 'miohere.device-recovery';
  static const _cipher = 'chacha20-poly1305';
  static List<int> _aad(String salt, String nonce) =>
      utf8.encode('$_type/1;$_profile;$_cipher;$salt;$nonce');
  static void _password(String password) {
    if (password.trim().runes.length < 12 || password.length > 1024) {
      throw const FormatException(
        'Use a recovery-file password of at least 12 characters',
      );
    }
  }

  static Future<SecretKey> _key(String password, List<int> salt) => Argon2id(
    parallelism: 1,
    memory: 65536,
    iterations: 3,
    hashLength: 32,
  ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);

  static Future<Uint8List> export(
    RecoveryCredential credential,
    String password,
  ) {
    _password(password);
    final data = credential._toJson();
    return Isolate.run(() async {
      final random = Random.secure();
      final salt = List.generate(16, (_) => random.nextInt(256));
      final nonce = List.generate(12, (_) => random.nextInt(256));
      final s = base64Encode(salt), n = base64Encode(nonce);
      final key = await _key(password, salt);
      try {
        final box = await Chacha20.poly1305Aead().encrypt(
          utf8.encode(jsonEncode(data)),
          secretKey: key,
          nonce: nonce,
          aad: _aad(s, n),
        );
        return Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'type': _type,
              'version': 1,
              'kdf': _profile,
              'cipher': _cipher,
              'salt': s,
              'nonce': n,
              'ciphertext': base64Encode(box.cipherText),
              'tag': base64Encode(box.mac.bytes),
            }),
          ),
        );
      } finally {
        key.destroy();
      }
    });
  }

  static Future<RecoveryCredential> import(
    Uint8List bytes,
    String password,
  ) async {
    _password(password);
    if (bytes.isEmpty || bytes.length > maxBytes) {
      throw const FormatException('Invalid recovery file size');
    }
    final decoded = await Isolate.run(() async {
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map ||
          raw.length != 8 ||
          raw['type'] != _type ||
          raw['version'] != 1 ||
          raw['kdf'] != _profile ||
          raw['cipher'] != _cipher ||
          [
            'salt',
            'nonce',
            'ciphertext',
            'tag',
          ].any((k) => raw[k] is! String)) {
        throw const FormatException('Unsupported recovery file');
      }
      final salt = base64Decode(raw['salt'] as String),
          nonce = base64Decode(raw['nonce'] as String);
      final ciphertext = base64Decode(raw['ciphertext'] as String),
          tag = base64Decode(raw['tag'] as String);
      if (salt.length != 16 ||
          nonce.length != 12 ||
          tag.length != 16 ||
          ciphertext.isEmpty ||
          ciphertext.length > 8192) {
        throw const FormatException('Invalid encrypted recovery file');
      }
      final key = await _key(password, salt);
      try {
        final plain = await Chacha20.poly1305Aead().decrypt(
          SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
          secretKey: key,
          aad: _aad(raw['salt'] as String, raw['nonce'] as String),
        );
        try {
          return _recoveryJson(utf8.decode(plain));
        } on FormatException {
          throw const FormatException('Invalid recovery credential data');
        }
      } on SecretBoxAuthenticationError {
        throw const FormatException(
          'The password is incorrect or the recovery file is damaged',
        );
      } finally {
        key.destroy();
      }
    });
    return RecoveryCredential._parse(decoded);
  }
}
