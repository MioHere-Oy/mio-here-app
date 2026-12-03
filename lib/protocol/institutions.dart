import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'wire.dart';

final _ed25519 = Ed25519();
final _grantDomain = ascii.encode('MioHere.publisher.v1\x00');
final _announcementDomain = ascii.encode('MioHere.announcement.v1\x00');
final _identityDomain = ascii.encode('miohere.identity.v1\x00');
final _endorsementDomain = ascii.encode('miohere.endorsement.v1\x00');

Object? _materialJson(String source) {
  final decoded = jsonDecode(source);
  var at = 0;
  void space() {
    while (at < source.length && ' \r\n\t'.contains(source[at])) {
      at++;
    }
  }

  String string() {
    final start = at++;
    while (source[at] != '"') {
      if (source[at] == '\\') {
        at++;
      }
      at++;
    }
    at++;
    return jsonDecode(source.substring(start, at)) as String;
  }

  void walk([int depth = 0]) {
    if (depth > 32) {
      throw const FormatException(
        'Subscription JSON nesting exceeds 32 levels',
      );
    }
    space();
    if (source[at] == '{') {
      at++;
      space();
      final keys = <String>{};
      if (source[at] == '}') {
        at++;
        return;
      }
      while (true) {
        space();
        final key = string();
        if (!keys.add(key)) {
          throw const FormatException('Duplicate JSON object key');
        }
        space();
        at++;
        walk(depth + 1);
        space();
        if (source[at++] == '}') return;
      }
    } else if (source[at] == '[') {
      at++;
      space();
      if (source[at] == ']') {
        at++;
        return;
      }
      while (true) {
        walk(depth + 1);
        space();
        if (source[at++] == ']') return;
      }
    } else if (source[at] == '"') {
      string();
    } else {
      while (at < source.length && !',]} \r\n\t'.contains(source[at])) {
        at++;
      }
    }
  }

  walk();
  return decoded;
}

/// JCS application profile: ASCII object keys, strings, booleans, null and
/// safe integers only. No floats or unchecked extension values are signed.
String canonicalMaterial(Object? value) {
  if (value is String) {
    final units = value.codeUnits;
    for (var i = 0; i < units.length; i++) {
      if (units[i] >= 0xd800 && units[i] <= 0xdbff) {
        if (++i >= units.length || units[i] < 0xdc00 || units[i] > 0xdfff) {
          throw const FormatException('Invalid Unicode in signed material');
        }
      } else if (units[i] >= 0xdc00 && units[i] <= 0xdfff) {
        throw const FormatException('Invalid Unicode in signed material');
      }
    }
    return jsonEncode(value);
  }
  if (value == null || value is bool) {
    return jsonEncode(value);
  }
  if (value is int && value.abs() <= 9007199254740991) return '$value';
  if (value is List) return '[${value.map(canonicalMaterial).join(',')}]';
  if (value is Map) {
    if (value.keys.any(
      (key) => key is! String || !RegExp(r'^[\x20-\x7e]+$').hasMatch(key),
    )) {
      throw const FormatException('Signed object keys must be ASCII');
    }
    final keys = value.keys.cast<String>().toList()..sort();
    return '{${keys.map((key) => '${jsonEncode(key)}:${canonicalMaterial(value[key])}').join(',')}}';
  }
  throw const FormatException('Unsupported signed JSON value');
}

class SubscriptionAuthority {
  SubscriptionAuthority(Map<String, String> keys)
    : keys = Map.unmodifiable(keys) {
    for (final entry in keys.entries) {
      if (entry.key != hex(digestPrefix(fromHex(entry.value, 32), 32))) {
        throw const FormatException(
          'MioHere issuer ID must equal the full public-key SHA-256',
        );
      }
    }
  }
  factory SubscriptionAuthority.configured() => SubscriptionAuthority(
    Map<String, String>.from(
      jsonDecode(
            const String.fromEnvironment(
              'MIOHERE_ISSUER_KEYS',
              defaultValue: '{}',
            ),
          )
          as Map,
    ),
  );
  final Map<String, String> keys;
}

enum IdentityProof { unverified, bareKey, selfDeclared, unknownIssuer, miohere }

class IdentityCertificate {
  IdentityCertificate(
    this.proof, {
    this.start = 0,
    this.end = 0xffffffff,
    this.issuerStart = 0,
    this.issuerEnd = 0xffffffff,
    this.website = '',
    this.serial = '',
  });
  final IdentityProof proof;
  final int start, end, issuerStart, issuerEnd;
  final String website, serial;
  bool validAt(int now) => now >= start && now <= end;
  String get label {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (!validAt(now)) {
      return now < start ? 'Identity not yet valid' : 'Identity expired';
    }
    return switch (proof) {
      IdentityProof.miohere when now < issuerStart =>
        'MioHere certificate not yet valid',
      IdentityProof.miohere when now > issuerEnd =>
        'MioHere certificate expired',
      IdentityProof.miohere => 'MioHere verified',
      IdentityProof.selfDeclared =>
        'Self-declared identity · not verified by MioHere',
      IdentityProof.unknownIssuer => 'Issuer not verified',
      IdentityProof.bareKey => 'Public key only · local label',
      IdentityProof.unverified => 'Identity not verified',
    };
  }
}

Future<bool> _verify(List<int> bytes, Uint8List key, Uint8List signature) =>
    _ed25519.verify(
      bytes,
      signature: Signature(
        signature,
        publicKey: SimplePublicKey(key, type: KeyPairType.ed25519),
      ),
    );

Future<bool> _verifyAnnouncement(
  List<int> bytes,
  Uint8List key,
  Uint8List signature,
) async => _verify([..._announcementDomain, ...bytes], key, signature);

class Institution {
  Institution._(this.id, this.name, this.root, this.publishers, this.json);
  final String id;
  final String name;
  final String root;
  final List<PublisherGrant> publishers;
  final Map<String, dynamic> json;
  IdentityCertificate identity = IdentityCertificate(IdentityProof.unverified);
  String get description {
    final package = json['subscription_package'];
    if (package is Map) {
      final identity = package['identity'];
      if (identity is Map && identity['description'] is String) {
        return identity['description'] as String;
      }
    }
    return json['description'] is String ? json['description'] as String : '';
  }

  String get fingerprint => hex(digestPrefix(fromHex(root, 32), 32));
  Institution withLocalName(String value) {
    if (identity.proof != IdentityProof.bareKey ||
        value.trim().isEmpty ||
        value.length > 120) {
      throw const FormatException('Enter a local label of 1–120 characters');
    }
    return Institution._(id, value.trim(), root, publishers, {
      ...json,
      'name': value.trim(),
    })..identity = identity;
  }

  static Future<List<Institution>> importMaterial(
    String source, {
    SubscriptionAuthority? authority,
  }) async {
    if (utf8.encode(source).length > 256 * 1024) {
      throw const FormatException('Subscription material exceeds 256 KiB');
    }
    authority ??= SubscriptionAuthority.configured();
    final trimmed = source.trim();
    if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(trimmed)) {
      final root = hex(fromHex(trimmed, 32));
      final id = 'sha256:${hex(digestPrefix(fromHex(root, 32), 32))}';
      return [
        Institution._(id, 'Imported key ${id.substring(7, 19)}', root, [], {
          'id': id,
          'name': 'Imported key ${id.substring(7, 19)}',
          'root_public_key': root,
          'publishers': [],
          'bare_public_key': true,
        })..identity = IdentityCertificate(IdentityProof.bareKey),
      ];
    }
    final raw = _materialJson(trimmed);
    if (raw is! Map<String, dynamic>) {
      throw const FormatException(
        'Expected an institution subscription package',
      );
    }
    if (raw['type'] == 'miohere.subscription-directory' &&
        raw['version'] == 1 &&
        raw['packages'] is List) {
      final result = <Institution>[];
      for (final package in raw['packages']) {
        result.add(await _readPackage(package, authority));
      }
      if (result.map((e) => e.id).toSet().length != result.length) {
        throw const FormatException('Duplicate institution identities');
      }
      return result;
    }
    if (raw['type'] == 'miohere.institution-subscription') {
      return [await _readPackage(raw, authority)];
    }
    throw const FormatException(
      'Expected a MioHere institution subscription package',
    );
  }

  /// Current app-local cache records. External imports use signed MioHere
  /// packages or a raw public key, never this internal representation.
  static Future<List<Institution>> restoreStoredMaterial(
    String source, {
    SubscriptionAuthority? authority,
  }) async {
    authority ??= SubscriptionAuthority.configured();
    final stored = readDirectory(source);
    return [
      for (final entry in stored)
        if (entry.json['subscription_package'] case final package?)
          await _readPackage(package, authority)
        else if (entry.json['bare_public_key'] == true)
          entry..identity = IdentityCertificate(IdentityProof.bareKey)
        else
          entry,
    ];
  }

  static Future<Institution> _readPackage(
    Object? value,
    SubscriptionAuthority authority,
  ) async {
    if (value is! Map<String, dynamic> ||
        value['type'] != 'miohere.institution-subscription' ||
        value['version'] != 1 ||
        value['identity'] is! Map<String, dynamic> ||
        value['identity_signature'] is! String ||
        value['publishers'] is! List ||
        value['endorsements'] is! List) {
      throw const FormatException(
        'Invalid signed institution subscription package',
      );
    }
    final identity = value['identity'] as Map<String, dynamic>;
    final name = identity['name'], root = identity['public_key'];
    final start = identity['not_before'], end = identity['not_after'];
    final website = identity['website'], serial = identity['serial'];
    if (identity['schema'] != 1 ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 120 ||
        root is! String ||
        start is! int ||
        end is! int ||
        start < 0 ||
        start >= end ||
        end > 0xffffffff ||
        website is! String ||
        website.length > 512 ||
        (identity['description'] != null &&
            (identity['description'] is! String ||
                (identity['description'] as String).length > 4000)) ||
        serial is! String ||
        serial.isEmpty ||
        serial.length > 120) {
      throw const FormatException('Invalid institution identity fields');
    }
    if (website.isNotEmpty &&
        (Uri.tryParse(website)?.scheme != 'https' ||
            Uri.tryParse(website)!.host.isEmpty)) {
      throw const FormatException('Institution website must be HTTPS');
    }
    final rootBytes = fromHex(root, 32);
    final signed = utf8.encode(canonicalMaterial(identity));
    if (!await _verify(
      [..._identityDomain, ...signed],
      rootBytes,
      fromHex(value['identity_signature'], 64),
    )) {
      throw const FormatException('Institution identity signature is invalid');
    }
    final grants = [
      for (final raw in value['publishers']) PublisherGrant.parse(raw),
    ];
    if (grants.isEmpty || grants.length > 64) {
      throw const FormatException(
        'A subscription package needs publisher authorizations',
      );
    }
    final id = 'sha256:${hex(digestPrefix(rootBytes, 32))}';
    final institution = Institution._(id, name, hex(rootBytes), grants, {
      'id': id,
      'name': name,
      'root_public_key': hex(rootBytes),
      'publishers': value['publishers'],
      'subscription_package': value,
    });
    for (final grant in grants) {
      if (!await grant.verifyGrant(rootBytes)) {
        throw const FormatException('Invalid publisher authorization');
      }
    }
    var proof = (value['endorsements'] as List).isEmpty
        ? IdentityProof.selfDeclared
        : IdentityProof.unknownIssuer;
    var issuerStart = 0, issuerEnd = 0xffffffff;
    if ((value['endorsements'] as List).length > 16) {
      throw const FormatException('Too many issuer endorsements');
    }
    for (final endorsement in value['endorsements']) {
      if (endorsement is! Map ||
          endorsement['claim'] is! Map ||
          endorsement['signature'] is! String) {
        throw const FormatException('Invalid issuer endorsement');
      }
      final claim = endorsement['claim'] as Map;
      final keyId = claim['issuer_key_id'],
          lo = claim['not_before'],
          hi = claim['not_after'];
      if (claim['schema'] != 1 ||
          keyId is! String ||
          claim['serial'] is! String ||
          claim['identity_sha256'] != hex(digestPrefix(signed, 32)) ||
          lo is! int ||
          hi is! int ||
          lo < 0 ||
          lo >= hi ||
          hi > 0xffffffff) {
        throw const FormatException('Invalid issuer identity binding');
      }
      final key = authority.keys[keyId];
      if (key != null) {
        if (!await _verify(
          [..._endorsementDomain, ...utf8.encode(canonicalMaterial(claim))],
          fromHex(key, 32),
          fromHex(endorsement['signature'], 64),
        )) {
          throw const FormatException(
            'miohere endorsement signature is invalid',
          );
        }
        // Prefer a currently valid endorsement over an expired rotation key.
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        if (proof != IdentityProof.miohere || (now >= lo && now <= hi)) {
          proof = IdentityProof.miohere;
          issuerStart = lo;
          issuerEnd = hi;
        }
      } else {
        fromHex(
          endorsement['signature'],
          64,
        ); // Unknown issuers cannot create a verified badge.
      }
    }
    institution.identity = IdentityCertificate(
      proof,
      start: start,
      end: end,
      issuerStart: issuerStart,
      issuerEnd: issuerEnd,
      website: website,
      serial: serial,
    );
    return institution;
  }

  static List<Institution> readDirectory(String source) {
    final document = jsonDecode(source);
    if (document is! Map ||
        document['version'] != 1 ||
        document['institutions'] is! List) {
      throw const FormatException(
        'Expected an MioHere v1 institution directory',
      );
    }
    final institutions = <Institution>[];
    final ids = <String>{};
    for (final entry in document['institutions'] as List) {
      if (entry is! Map<String, dynamic>) {
        throw const FormatException('Invalid institution');
      }
      final id = entry['id'];
      final name = entry['name'];
      final root = entry['root_public_key'];
      final publishers = entry['publishers'];
      if (id is! String ||
          id.trim().isEmpty ||
          id.length > 120 ||
          !ids.add(id) ||
          name is! String ||
          name.trim().isEmpty ||
          name.length > 120 ||
          root is! String ||
          publishers is! List) {
        throw const FormatException('Invalid institution record');
      }
      final normalizedRoot = hex(fromHex(root, 32));
      institutions.add(
        Institution._(id, name, normalizedRoot, [
          for (final publisher in publishers) PublisherGrant.parse(publisher),
        ], entry),
      );
    }
    return institutions;
  }
}

class PublisherGrant {
  PublisherGrant._(this.publicKey, this.start, this.end, this.signature);
  final Uint8List publicKey;
  final int start;
  final int end;
  final Uint8List signature;

  String get id => hex(digestPrefix(publicKey, 16));
  Future<bool> verifyGrant(Uint8List root) async => await _verify(
    [..._grantDomain, ...root, ...publicKey, ...uint32(start), ...uint32(end)],
    root,
    signature,
  );

  static PublisherGrant parse(Object? raw) {
    if (raw is! Map ||
        raw['public_key'] is! String ||
        raw['signature'] is! String ||
        raw['not_before'] is! int ||
        raw['not_after'] is! int) {
      throw const FormatException('Invalid publisher grant');
    }
    final start = raw['not_before'] as int;
    final end = raw['not_after'] as int;
    if (start < 0 || end <= start || end > 0xffffffff) {
      throw const FormatException('Invalid publisher grant dates');
    }
    return PublisherGrant._(
      fromHex(raw['public_key'], 32),
      start,
      end,
      fromHex(raw['signature'], 64),
    );
  }

  Future<bool> permits(
    Institution institution,
    Announcement message,
    int now,
  ) async {
    if (id != message.publisher ||
        now < start ||
        now > end ||
        message.issued < start ||
        message.issued > end) {
      return false;
    }
    final root = fromHex(institution.root, 32);
    return await verifyGrant(root) &&
        await _verifyAnnouncement(message.signed, publicKey, message.signature);
  }
}

class Announcement {
  Announcement._(
    this.publisher,
    this.issued,
    this.sequence,
    this.text,
    this.signed,
    this.signature,
  );
  final String publisher;
  final int issued;
  final int sequence;
  final String text;
  final Uint8List signed;
  final Uint8List signature;
  String get id => '$publisher:$sequence';

  static Announcement? decode(Uint8List data) {
    if (!hasHeader(data, 3) || data.length < 94 || data.length > 165) {
      return null;
    }
    final length = data[28];
    if (length < 1 || length > 72 || data.length != 29 + length + 64) {
      return null;
    }
    try {
      return Announcement._(
        hex(data.sublist(4, 20)),
        read32(data, 20),
        read32(data, 24),
        utf8.decode(data.sublist(29, 29 + length)),
        data.sublist(0, 29 + length),
        data.sublist(29 + length),
      );
    } on FormatException {
      return null;
    }
  }

  Future<Institution?> verify(
    Iterable<Institution> institutions,
    DateTime clock,
  ) async {
    final now = clock.millisecondsSinceEpoch ~/ 1000;
    if (issued > now + 300) return null;
    final authorized = <Institution>[];
    final rawKeys = <Institution>[];
    for (final institution in institutions) {
      if (!institution.identity.validAt(now)) continue;
      if (institution.identity.proof == IdentityProof.bareKey) {
        if (publisher == hex(digestPrefix(fromHex(institution.root, 32), 16)) &&
            await _verifyAnnouncement(
              signed,
              fromHex(institution.root, 32),
              signature,
            )) {
          rawKeys.add(institution);
        }
        continue;
      }
      for (final grant in institution.publishers) {
        if (await grant.permits(institution, this, now)) {
          authorized.add(institution);
          break;
        }
      }
    }
    // A manually imported signer alias must not suppress the same signer's
    // institution package. Conflicting institutional roots still fail closed.
    final candidates = authorized.isNotEmpty ? authorized : rawKeys;
    if (candidates.isEmpty ||
        candidates.map((entry) => entry.root).toSet().length != 1) {
      return null;
    }
    return candidates.reduce(
      (a, b) => a.identity.proof.index >= b.identity.proof.index ? a : b,
    );
  }
}
