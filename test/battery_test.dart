import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/domain/battery.dart';

void main() {
  test(
    'current board percentage agrees with firmware endpoints and integer interpolation',
    () {
      expect(batteryPercentage(3000), 0);
      expect(batteryPercentage(3600), 50);
      expect(batteryPercentage(4100), 91);
      expect(batteryPercentage(4140), 95);
      expect(batteryPercentage(4200), 100);
      expect(batteryPercentage(2900), 0);
      expect(batteryPercentage(4250), 100);
    },
  );
  test(
    'missing and non-single-cell readings do not masquerade as empty or full',
    () {
      for (final value in <int?>[null, 0, -1, 8400, 65535]) {
        expect(batteryPercentage(value), isNull);
      }
    },
  );
}
