import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/domain/tag_heatmap.dart';
import 'package:miohere_app/protocol/wire.dart';

void main() {
  test('one kilometre is the finest scale, including Finnish latitudes', () {
    expect(HeatCell.scalesKm, [1, 5, 10, 20]);
    for (final lat in [0.0, 25.0, 60.17, 69.0, 84.0, -60.0]) {
      for (var scale = 0; scale < 4; scale++) {
        final c = HeatCell.fromPosition(lat, 24.94, scale: scale);
        expect(c.valid, isTrue);
        expect(
          (c.north - c.south) * 110.574,
          greaterThanOrEqualTo(c.sizeKm - 1e-8),
        );
        final extreme = math.max(c.north.abs(), c.south.abs());
        final width =
            (c.east - c.west) *
            math.pi /
            180 *
            6356.7523 *
            math.cos(extreme * math.pi / 180);
        expect(width, greaterThanOrEqualTo(c.sizeKm - 1e-8));
      }
    }
    expect(() => HeatCell.fromPosition(91, 0), throwsFormatException);
    expect(() => HeatCell.fromPosition(0, 0, scale: -1), throwsFormatException);
  });
  test(
    'positions in one area produce identical wire data without raw coordinates',
    () {
      final cell = HeatCell.fromPosition(60.17, 24.94);
      final a = HeatCell.fromPosition(
        cell.latitude + .00001,
        cell.longitude + .00001,
      );
      final b = HeatCell.fromPosition(
        cell.latitude - .00001,
        cell.longitude - .00001,
      );
      final first = HeatContribution('11' * 8, 1, a, const ['hiking']).encode();
      final second = HeatContribution('11' * 8, 1, b, const [
        'hiking',
      ]).encode();
      expect(first, second);
      final parsed = TagPacket.decode(first) as HeatContribution;
      expect(parsed.cell, cell);
      expect(parsed.tags, ['hiking']);
      expect(HeatContribution('11' * 8, 2, null, const []).encode().length, 17);
      final invalid = Uint8List.fromList(first)..[17] = 99;
      expect(TagPacket.decode(invalid), isNull);
      expect(TagPacket.decode(Uint8List.fromList([...first, 0])), isNull);
    },
  );
  test(
    'aggregation deduplicates nodes, moves replace old areas, withdrawal prevents replay',
    () {
      final map = TagHeatmap(), now = DateTime(2026, 12, 1);
      final a = HeatCell.fromPosition(60.17, 24.94),
          b = HeatCell.fromPosition(61, 25);
      map.observe('a', 1, a, ['hiking'], now);
      map.observe('a', 2, a, ['hiking'], now);
      map.observe('b', 1, a, ['hiking'], now);
      expect(map.areas('hiking', now).single.count, 2);
      map.observe('a', 3, b, ['hiking'], now);
      expect(map.areas('hiking', now).length, 2);
      map.observe('a', 4, null, [], now);
      expect(map.observe('a', 3, b, ['hiking'], now), isFalse);
      expect(map.areas('hiking', now).single.count, 1);
      expect(
        map.areas('hiking', now.add(const Duration(minutes: 15))),
        isEmpty,
      );
    },
  );
}
