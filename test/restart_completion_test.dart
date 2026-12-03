import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/restart_completion.dart';

void main() {
  test(
    'reboot disconnect can precede a failed GATT write completion',
    () async {
      final gone = Completer<void>();
      await awaitRestartDisconnect(
        send: () async {
          gone.complete();
          throw StateError('GATT_ERROR 133');
        },
        disconnected: gone.future,
      );
    },
  );
  test('a failed write without disconnect stays a failure', () async {
    final failure = StateError('Permission denied');
    await expectLater(
      awaitRestartDisconnect(
        send: () async {
          throw failure;
        },
        disconnected: Completer<void>().future,
        timeout: const Duration(milliseconds: 5),
      ),
      throwsA(same(failure)),
    );
  });
  test('successful write requires an observed disconnect too', () async {
    await expectLater(
      awaitRestartDisconnect(
        send: () async {},
        disconnected: Completer<void>().future,
        timeout: const Duration(milliseconds: 5),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });
}
