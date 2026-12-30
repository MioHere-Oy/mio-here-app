import 'dart:convert';
import 'package:miohere_app/protocol/handheld_feed.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/institutions.dart';
import 'package:miohere_app/protocol/wire.dart';

void main() {
  late Map<String, dynamic> fixture;
  late SubscriptionAuthority authority;
  setUpAll(() async {
    final result = await Process.run('python', [
      '-c',
      r'''
import importlib.util,json,time,hashlib,struct
from pathlib import Path
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
p=Path('scripts/subscription_material.py').resolve()
s=importlib.util.spec_from_file_location('material',p); m=importlib.util.module_from_spec(s); s.loader.exec_module(m)
root=Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
issuer=Ed25519PrivateKey.from_private_bytes(bytes(range(32,64)))
publisher=Ed25519PrivateKey.from_private_bytes(bytes(range(64,96)))
now=int(time.time()); package=m.create(root,publisher,'阿尔托大学 (TEST)','https://example.org',now-60,now+3600,'test-id',description='Campus notices for students and staff.')
m.endorse(package,issuer,now-60,now+1800,'test-issuer')
public=issuer.public_key().public_bytes_raw(); pub=publisher.public_key().public_bytes_raw()
body=b'Subscribed update'
header=bytes([73,72,1,3])+hashlib.sha256(pub).digest()[:16]+struct.pack('<IIB',now,1,len(body))
message=header+body
message+=publisher.sign(b'MioHere.announcement.v1'+bytes([0])+message)
expired=json.loads(json.dumps(package)); expired['endorsements']=[]
m.endorse(expired,issuer,now-3600,now-60,'expired-test')
old=m.create(root,publisher,'Expired identity (TEST)','',now-3600,now-60,'expired-identity')
other_domain=json.loads(json.dumps(package)); g=other_domain['publishers'][0]
g['signature']=root.sign(b'Other.publisher.v1'+bytes([0])+root.public_key().public_bytes_raw()+pub+struct.pack('<II',g['not_before'],g['not_after'])).hex()
other_message=header+body
other_message+=publisher.sign(b'Other.announcement.v1'+bytes([0])+other_message)
print(json.dumps({'package':package,'expired':expired,'expired_identity':old,'other_domain':other_domain,'other_message':other_message.hex(),'authority':{hashlib.sha256(public).hexdigest():public.hex()},'message':message.hex(),'raw_key':pub.hex()},ensure_ascii=True))
''',
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    fixture = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    authority = SubscriptionAuthority(
      Map<String, String>.from(fixture['authority']),
    );
  });

  Map<String, dynamic> copy() =>
      jsonDecode(jsonEncode(fixture['package'])) as Map<String, dynamic>;

  test('keyboard grant preserves signed fields and refuses expiry', () async {
    final org = (await Institution.importMaterial(
      jsonEncode(copy()),
      authority: authority,
    )).single;
    final grant = org.publishers.single;
    final bytes = await handheldFeedCommand(org, grant, grant.start);
    const exportPath = String.fromEnvironment('T9_PUBLIC_TEST_VECTOR');
    if (exportPath.isNotEmpty) {
      await File(
        exportPath,
      ).writeAsBytes([...bytes, ...fromHex(fixture['message'])]);
    }
    expect(bytes.sublist(0, 5), [240, 77, 72, 1, 12]);
    expect(hex(bytes.sublist(5, 37)), org.root);
    expect(bytes.sublist(37, 69), grant.publicKey);
    expect(read32(bytes, 69), grant.start);
    expect(read32(bytes, 73), grant.end);
    expect(bytes.sublist(77, 141), grant.signature);
    expect(read32(bytes, 141), org.identity.start);
    expect(read32(bytes, 145), org.identity.end);
    expect(bytes[149], bytes.length - 150);
    expect(utf8.decode(bytes.sublist(150)), org.name);
    await expectLater(
      handheldFeedCommand(org, grant, grant.end + 1),
      throwsFormatException,
    );
    expect(handheldFeedSaved([240, 77, 72, 1, 12, 0]), isTrue);
    expect(handheldFeedSaved([240, 77, 72, 1, 11, 0]), isFalse);
    expect(handheldFeedSaved([240, 77, 72, 1, 12, 4]), isFalse);
  });

  test(
    'signed channel introduction is readable and cannot be replaced',
    () async {
      final institution = (await Institution.importMaterial(
        jsonEncode(copy()),
        authority: authority,
      )).single;
      expect(institution.description, 'Campus notices for students and staff.');
      final changed = copy();
      (changed['identity'] as Map)['description'] = 'Forged introduction';
      await expectLater(
        Institution.importMaterial(jsonEncode(changed), authority: authority),
        throwsFormatException,
      );
    },
  );

  test(
    'only MioHere publisher and announcement signature domains are accepted',
    () async {
      await expectLater(
        Institution.importMaterial(
          jsonEncode(fixture['other_domain']),
          authority: authority,
        ),
        throwsFormatException,
      );
      final institution = (await Institution.importMaterial(
        jsonEncode(copy()),
        authority: authority,
      )).single;
      expect(
        await Announcement.decode(
          fromHex(fixture['other_message']),
        )!.verify([institution], DateTime.now()),
        isNull,
      );
    },
  );

  test(
    'expired issuer proof is distinguished from expired institution identity',
    () async {
      final issuer = (await Institution.importMaterial(
        jsonEncode(fixture['expired']),
        authority: authority,
      )).single;
      expect(issuer.identity.label, 'MioHere certificate expired');
      final identity = (await Institution.importMaterial(
        jsonEncode(fixture['expired_identity']),
        authority: authority,
      )).single;
      expect(identity.identity.label, 'Identity expired');
      expect(
        await Announcement.decode(
          fromHex(fixture['message']),
        )!.verify([identity], DateTime.now()),
        isNull,
      );
    },
  );

  test(
    'Python package proves institution name, authorization and miohere issuer in Flutter',
    () async {
      final institution = (await Institution.importMaterial(
        jsonEncode(copy()),
        authority: authority,
      )).single;
      expect(institution.name, '阿尔托大学 (TEST)');
      expect(institution.identity.label, 'MioHere verified');
      final message = Announcement.decode(fromHex(fixture['message']))!;
      expect(
        (await message.verify([institution], DateTime.now()))?.root,
        institution.root,
      );
      final restored = (await Institution.restoreStoredMaterial(
        jsonEncode({
          'version': 1,
          'institutions': [institution.json],
        }),
        authority: authority,
      )).single;
      expect(restored.identity.label, 'MioHere verified');
    },
  );

  test(
    'unknown issuer and self declaration never become MioHere verified',
    () async {
      final unknown = (await Institution.importMaterial(
        jsonEncode(copy()),
        authority: SubscriptionAuthority({}),
      )).single;
      expect(unknown.identity.proof, IdentityProof.unknownIssuer);
      final self = copy()..['endorsements'] = [];
      final imported = (await Institution.importMaterial(
        jsonEncode(self),
        authority: authority,
      )).single;
      expect(imported.identity.proof, IdentityProof.selfDeclared);
      expect(imported.identity.label, isNot('MioHere verified'));
    },
  );

  test(
    'tampered name, issuer signature and publisher grant are rejected',
    () async {
      final name = copy();
      name['identity']['name'] = 'Forged University';
      final endorsement = copy();
      endorsement['endorsements'][0]['signature'] = '00' * 64;
      final grant = copy();
      grant['publishers'][0]['signature'] = '00' * 64;
      for (final package in [name, endorsement, grant]) {
        await expectLater(
          Institution.importMaterial(jsonEncode(package), authority: authority),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'root keys are pinned outside material; duplicate keys and floats are rejected',
    () async {
      final value = jsonEncode(copy());
      await expectLater(
        Institution.importMaterial(
          value.replaceFirst('"version":1', '"version":1,"version":1'),
          authority: authority,
        ),
        throwsFormatException,
      );
      expect(
        () => SubscriptionAuthority({'claimed': '00' * 32}),
        throwsFormatException,
      );
      expect(() => canonicalMaterial({'a': 1.5}), throwsFormatException);
    },
  );

  test(
    'bare public key uses a local label and cannot claim verified identity',
    () async {
      final raw = (await Institution.importMaterial(
        fixture['raw_key'] as String,
        authority: authority,
      )).single;
      final labelled = raw.withLocalName('My club');
      expect(labelled.identity.proof, IdentityProof.bareKey);
      expect(labelled.name, 'My club');
      expect(labelled.fingerprint, raw.fingerprint);
      final institution = (await Institution.importMaterial(
        jsonEncode(copy()),
        authority: authority,
      )).single;
      expect(
        (await Announcement.decode(
          fromHex(fixture['message']),
        )!.verify([labelled, institution], DateTime.now()))?.root,
        institution.root,
        reason:
            'A raw signer alias must not hide a valid institution subscription',
      );
      expect(
        await Announcement.decode(
          fromHex(fixture['message']),
        )!.verify([labelled], DateTime.now()),
        isNotNull,
      );
    },
  );
}
