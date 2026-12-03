import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/institutions.dart';
import 'package:miohere_app/protocol/wire.dart';

late String directory;
late String payloadHex;

void main() {
  setUpAll(() async {
    final result = await Process.run('python', [
      '-c',
      r"""
import importlib.util,hashlib,json,struct,time
from pathlib import Path
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
p=Path('scripts/subscription_material.py')
s=importlib.util.spec_from_file_location('material',p);m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
root=Ed25519PrivateKey.from_private_bytes(bytes(range(32)))
publisher=Ed25519PrivateKey.from_private_bytes(bytes(range(32,64)))
now=int(time.time());package=m.create(root,publisher,'Test Institution','',now-60,now+3600,'TEST-ONLY')
public=publisher.public_key().public_bytes_raw();body=b'x'*72
payload=b'IH'+bytes([1,3])+hashlib.sha256(public).digest()[:16]+struct.pack('<IIB',now,1,len(body))+body
payload+=publisher.sign(b'MioHere.announcement.v1\0'+payload)
directory={'version':1,'institutions':[{'id':'test','name':'Test Institution','root_public_key':root.public_key().public_bytes_raw().hex(),'publishers':package['publishers']}]}
print(json.dumps({'directory':directory,'payload':payload.hex()}))
""",
    ]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final data = jsonDecode(result.stdout as String) as Map;
    directory = jsonEncode(data['directory']);
    payloadHex = data['payload'] as String;
  });
  test(
    'offline Flutter verification accepts the real issuer payload',
    () async {
      final institutions = Institution.readDirectory(directory);
      final payload = fromHex(payloadHex);
      expect(payload, hasLength(165));
      final notice = Announcement.decode(payload)!;
      final now = DateTime.fromMillisecondsSinceEpoch(notice.issued * 1000);
      expect(notice.text, 'x' * 72);
      expect(notice.sequence, 1);
      expect((await notice.verify(institutions, now))?.id, 'test');
      expect(await notice.verify([], now), isNull);
      expect(
        await notice.verify(institutions, now.add(const Duration(hours: 2))),
        isNull,
      );
      expect(
        await notice.verify(
          institutions,
          now.subtract(const Duration(minutes: 6)),
        ),
        isNull,
      );

      payload[29] = 'y'.codeUnitAt(0);
      expect(
        await Announcement.decode(payload)!.verify(institutions, now),
        isNull,
      );

      final alteredDirectory = jsonDecode(directory) as Map<String, dynamic>;
      final grant = alteredDirectory['institutions'][0]['publishers'][0];
      grant['signature'] = '00' * 64;
      final unauthorized = Institution.readDirectory(
        jsonEncode(alteredDirectory),
      );
      expect(await notice.verify(unauthorized, now), isNull);
    },
  );
}
