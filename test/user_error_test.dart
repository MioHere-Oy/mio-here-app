import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/user_error.dart';

void main() {
  test('connection establishment failure gives actionable radio guidance', () {
    final message = userError(
      Exception(
        'FlutterBluePlusException | connect | android-code: 62 | CONNECTION_FAILED_ESTABLISHMENT',
      ),
    );
    expect(message, contains('nearby'));
    expect(message, contains('reconnect'));
    expect(message, isNot(contains('android-code')));
    expect(message, isNot(contains('62')));
  });
  test(
    'a radio-terminated connection gives guidance without the Android status code',
    () {
      final message = userError(
        Exception(
          'FlutterBluePlusException | connect | android-code: 19 | REMOTE_USER_TERMINATED_CONNECTION',
        ),
      );
      expect(message, contains('reconnect'));
      expect(message, contains('Pair again'));
      expect(message, isNot(contains('android-code')));
    },
  );
  test(
    'interrupted firmware transfer gives recovery guidance without native codes',
    () {
      expect(
        userError(StateError('Firmware update was interrupted')),
        'The update was interrupted. Keep the radio powered and try again.',
      );
    },
  );
  test(
    'pairing failures explain the physical recovery without internal codes',
    () {
      final message = userError(
        Exception(
          'FlutterBluePlusException | createBond | fbp-code: 626436305 | BmBondStateEnum.none',
        ),
      );
      expect(message, contains('RST'));
      expect(message, contains('Pair again'));
      expect(message, isNot(contains('626436305')));
      expect(message, isNot(contains('Exception')));
    },
  );
  test(
    'timeouts suggest reconnecting and unknown failures hide implementation details',
    () {
      expect(userError(TimeoutException('request 22')), contains('reconnect'));
      final message = userError(StateError('secret implementation detail'));
      expect(message, 'Could not complete this action. Please try again.');
    },
  );
}
