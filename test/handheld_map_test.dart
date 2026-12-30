import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:miohere_app/platform/tmap.dart';
import 'package:miohere_app/protocol/handheld_map.dart';

void main() {
  final map = HandheldMap(const LatLng(60.17, 24.94));
  test('map block only contains tile bounds, bitmap and public places', () {
    expect([map.west, map.north], [2331, 1185]);
    final tiles = List.generate(
      4,
      (_) => Uint8List(256 * 256 * 4)..fillRange(0, 256 * 256 * 4, 255),
    );
    final data = map.encode(tiles, [
      const MapPoi('1', LatLng(60.17, 24.94), 1, 'Keskusta'),
      const MapPoi('2', LatLng(60.17, 24.94), 1, 'Same bin'),
      const MapPoi('3', LatLng(0, 0), 1, 'Outside'),
    ]);
    expect(data[5], 1);
    expect(data.length, 8198 + 24 + 16);
    expect(data.sublist(6, 8198).every((b) => b == 0), true);
    expect(data.sublist(8200, 8208), 'Keskusta'.codeUnits);
    final frames = mapChunks(data).toList();
    expect(frames.last[7], 1);
    expect(frames.expand((f) => f.skip(8)), orderedEquals(data));
    expect(mapAcknowledged([240, 77, 72, 1, 14, 0, 160, 0], 160), isTrue);
    expect(mapAcknowledged([240, 77, 72, 1, 14, 0, 160, 0], 320), isFalse);
    expect(() => map.encode(tiles.sublist(1), []), throwsFormatException);
  });
  test('street-level map uses the correct zoom and bounds', () {
    final sheet = HandheldMap(const LatLng(60.17, 24.94), detail: true);
    expect([sheet.west, sheet.north], [9326, 4741]);
    expect(sheet.bounds[0] < 24.94 && sheet.bounds[2] > 24.94, true);
    expect(sheet.bounds[1] < 60.17 && sheet.bounds[3] > 60.17, true);
    final tiles = List.generate(
      4,
      (_) => Uint8List(256 * 256 * 4)..fillRange(0, 256 * 256 * 4, 255),
    );
    final data = sheet.encode(tiles, [
      const MapPoi('1', LatLng(60.17, 24.94), 1, 'Helsinki'),
    ]);
    expect(data[0], 2);
    expect(data.sublist(8198, 8200), [134, 178]);
  });
  const path = String.fromEnvironment('T9_HELSINKI_FIXTURE');
  if (path.isNotEmpty) {
    test('encode native Helsinki TMAP RGB565 and real place records', () {
      final tiles = List.generate(4, (i) {
        final raw = File('$path/map$i.raw').readAsBytesSync();
        final rgba = Uint8List(256 * 256 * 4);
        for (var j = 0; j < 65536; j++) {
          final v = raw[j * 2] + 256 * raw[j * 2 + 1];
          rgba[j * 4] = (v >> 11) * 255 ~/ 31;
          rgba[j * 4 + 1] = ((v >> 5) & 63) * 255 ~/ 63;
          rgba[j * 4 + 2] = (v & 31) * 255 ~/ 31;
          rgba[j * 4 + 3] = 255;
        }
        return rgba;
      });
      final places = File('$path/pois.tsv').readAsLinesSync().map((line) {
        final f = line.split('\t');
        return MapPoi(
          f[0],
          LatLng(int.parse(f[1]) / 1e7, int.parse(f[2]) / 1e7),
          1,
          f[3],
        );
      }).toList();
      final data = HandheldMap(
        const LatLng(60.17, 24.94),
        detail: const bool.fromEnvironment("DETAIL"),
      ).encode(tiles, places);
      expect(data[5], greaterThan(0));
      File('$path/map.bin').writeAsBytesSync(data);
    });
  }
}
