import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/ui/heatmap_layer.dart';

void main() {
  test(
    'heat decays continuously around coarse cell centres without square edges',
    () {
      final field = heatDensity(101, 101, [
        (x: 50, y: 50, sigma: 10, weight: 1),
      ]);
      expect(field[50 * 101 + 50], closeTo(1, 1e-6));
      expect(field[50 * 101 + 60], closeTo(.60653, 1e-4));
      expect(field[50 * 101 + 70], closeTo(.13533, 1e-4));
      expect(field[60 * 101 + 50], closeTo(field[50 * 101 + 60], 1e-6));
      expect(field[50 * 101 + 81], 0);
      final pixels = heatPixels(field);
      for (var i = 0; i < field.length; i++) {
        for (var c = 0; c < 3; c++) {
          expect(pixels[i * 4 + c], lessThanOrEqualTo(pixels[i * 4 + 3]));
        }
      }
      expect(
        pixels[(50 * 101 + 70) * 4 + 3],
        lessThan(pixels[(50 * 101 + 50) * 4 + 3]),
      );
    },
  );
  test(
    'neighbouring contributions add as density before applying the gradient',
    () {
      final one = heatDensity(51, 51, [(x: 25, y: 25, sigma: 8, weight: 1)]);
      final two = heatDensity(51, 51, [
        (x: 25, y: 25, sigma: 8, weight: 1),
        (x: 25, y: 25, sigma: 8, weight: 1),
      ]);
      expect(two[25 * 51 + 25], closeTo(one[25 * 51 + 25] * 2, 1e-6));
      final first = heatPixels(one), second = heatPixels(two);
      expect(first[(25 * 51 + 25) * 4], isNot(second[(25 * 51 + 25) * 4]));
    },
  );
}
