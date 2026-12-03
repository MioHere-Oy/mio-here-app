import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/companion.dart';

void main() {
  test('Tag business requires the corrected channel-name firmware', () {
    final radio = Companion();
    for (final version in [
      '',
      'MeshCore-1.0.0',
      'MioHere-0.7.0',
      'MioHere-0.8.0',
    ]) {
      radio.firmware = version;
      expect(radio.supportsPrivateTags, isFalse, reason: version);
    }
    for (final version in [
      'MioHere-0.8.1',
      'MioHere-0.8.2',
      'MioHere-0.9.0',
      'MioHere-1.0.0',
    ]) {
      radio.firmware = version;
      expect(radio.supportsPrivateTags, isTrue, reason: version);
    }
  });
}
