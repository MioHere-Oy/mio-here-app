import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/recovery_credentials.dart';
import 'package:miohere_app/application/online_service.dart';
import 'package:miohere_app/platform/device_recovery_server.dart';
import 'recovery_credentials_test.dart' as fixture;

void main() {
  test(
    'unreachable recovery service preserves the locally saved credential',
    () async {
      final port = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final origin = 'https://127.0.0.1:${port.port}';
      await port.close();
      final credentials = RecoveryCredentials(fixture.MemoryVault());
      final credential = await credentials.ensure(fixture.info, fixture.proof);
      await expectLater(
        recoveryServiceFor(origin).revoke(credential),
        throwsA(
          isA<OnlineServiceException>().having(
            (e) => e.failure,
            'failure',
            OnlineFailure.connection,
          ),
        ),
      );
      expect(
        (await credentials.list()).single.proof.credentialId,
        credential.proof.credentialId,
      );
    },
  );

  test(
    'real HTTPS recovery requests meet the bounded non-chunked server contract',
    () async {
      // Dedicated TEST ONLY certificate; never the active lab or factory key.
      final serverContext = SecurityContext()
        ..useCertificateChain(
          'test/fixtures/miohere-transport-TEST-ONLY-cert.pem',
        )
        ..usePrivateKey('test/fixtures/miohere-transport-TEST-ONLY-key.pem');
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        serverContext,
      );
      addTearDown(() => server.close(force: true));
      final origin = 'https://127.0.0.1:${server.port}', lengths = <int>[];
      server.listen((request) async {
        // Mirrors the independently implemented Python endpoint's wire limit,
        // including rejecting chunked bodies before credential verification.
        if (request.contentLength <= 0 ||
            request.contentLength > 8192 ||
            request.headers.value('transfer-encoding') != null) {
          request.response.statusCode = 403;
          await request.response.close();
          return;
        }
        final bytes = await request.fold<List<int>>(
          [],
          (result, part) => result..addAll(part),
        );
        expect(bytes.length, request.contentLength);
        lengths.add(request.contentLength);
        final body = jsonDecode(utf8.decode(bytes)) as Map;
        final Map<String, Object> response;
        if (request.uri.path == '/recovery/challenge') {
          expect(body.keys.toSet(), {'proof', 'purpose', 'receiver'});
          expect(body['purpose'], 'revoke');
          response = {
            'request_id': '12' * 16,
            'nonce': base64Encode(List.filled(32, 3)),
            'expires': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 60,
            'origin': origin,
          };
        } else {
          expect(request.uri.path, '/recovery/revoke');
          expect(base64Decode(body['signature'] as String).length, 64);
          response = {'revoked': true};
        }
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(response));
        await request.response.close();
      });
      final trusted = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(
          'test/fixtures/miohere-transport-TEST-ONLY-cert.pem',
        );
      final service = recoveryServiceFor(
        origin,
        clientFactory: (_) => HttpClient(context: trusted),
      );
      final credential = await RecoveryCredentials(
        fixture.MemoryVault(),
      ).ensure(fixture.info, fixture.proof);
      await service.revoke(credential);
      expect(lengths.length, 2);
      expect(lengths, everyElement(inInclusiveRange(1, 8192)));
    },
  );
}
