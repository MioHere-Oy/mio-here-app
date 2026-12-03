import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/online_service.dart';
import 'package:miohere_app/application/user_error.dart';

void main() {
  test(
    'HTTPS failures give online guidance without radio or internal details',
    () async {
      for (final error in <Exception>[
        const SocketException('private-server-host'),
        TimeoutException('private recovery request'),
        const HttpException('HTTP 503 internal route'),
        const HandshakeException('private certificate detail'),
      ]) {
        Object? failure;
        try {
          await onlineRequest<void>(() async => throw error);
        } catch (e) {
          failure = e;
        }
        expect(failure, isA<OnlineServiceException>());
        final text = userError(failure!);
        expect(text, isNot(contains('radio did not respond')));
        expect(text, isNot(contains('private')));
        expect(text, isNot(contains('503')));
        expect(text, anyOf(contains('Try again'), contains('try again')));
      }
    },
  );

  test(
    'validation errors and radio timeouts retain their own handling',
    () async {
      const invalid = FormatException('signature invalid');
      await expectLater(
        onlineRequest<void>(() async => throw invalid),
        throwsA(same(invalid)),
      );
      expect(
        userError(TimeoutException('radio request')),
        contains('reconnect'),
      );
    },
  );
}
