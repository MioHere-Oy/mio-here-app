import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/maintenance.dart';

void main() {
  test('event receive negotiation requires firmware 0.11.1 or later', () {
    for (final version in [
      'MioHere-0.10.9',
      'MioHere-0.11.0',
      '',
      'MeshCore-1.0.0',
    ]) {
      expect(supportsEventReception(version), isFalse);
    }
    for (final version in [
      'MioHere-0.11.1',
      'MioHere-0.12.0',
      'MioHere-1.0.0',
    ]) {
      expect(supportsEventReception(version), isTrue);
    }
  });
  test('event and heartbeat modes keep the same explicit stop command', () {
    expect(foregroundCommand(true).last, 1);
    expect(foregroundCommand(true, eventDriven: true).last, 2);
    expect(foregroundCommand(false, eventDriven: true).last, 0);
  });
}
