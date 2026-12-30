import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:latlong2/latlong.dart';
import '../platform/tmap.dart';
import 'wire.dart';

/// A two by two block of public TMAP tiles. Never sample the Flutter canvas,
/// user markers, heatmap, current position or other private overlays.
class HandheldMap {
  HandheldMap(LatLng center, {this.detail = false})
    : west = ((x(center.longitude) * (detail ? 4 : 1)).round() - 1).clamp(
        0,
        detail ? 16382 : 4094,
      ),
      north = ((y(center.latitude) * (detail ? 4 : 1)).round() - 1).clamp(
        0,
        detail ? 16382 : 4094,
      );
  final bool detail;
  int get factor => detail ? 4 : 1;
  int get world => 4096 * factor;
  final int west, north;
  static double x(double lon) => (lon + 180) * 4096 / 360;
  static double y(double lat) {
    final r = lat.clamp(-85.05112878, 85.05112878) * math.pi / 180;
    return (1 - math.log(math.tan(math.pi / 4 + r / 2)) / math.pi) * 2048;
  }

  double latitude(int row) =>
      360 /
          math.pi *
          math.atan(math.exp((2048 - row / factor) * math.pi / 2048)) -
      90;
  List<double> get bounds => [
    west * 360 / world - 180,
    latitude(north + 2),
    (west + 2) * 360 / world - 180,
    latitude(north),
  ];

  Future<Uint8List> fromTmap(TmapFile source) async {
    final tiles = <Uint8List>[];
    for (var i = 0; i < 4; i++) {
      final png = await source.tile(
        west + i % 2,
        north + i ~/ 2,
        detail ? 14 : 12,
      );
      if (png == null) throw const FormatException('Incomplete TMAP coverage');
      final codec = await ui.instantiateImageCodec(png);
      try {
        final frame = await codec.getNextFrame();
        try {
          if (frame.image.width != 256 || frame.image.height != 256) {
            throw const FormatException();
          }
          final bytes = await frame.image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          tiles.add(Uint8List.sublistView(bytes!));
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
    final pois = <MapPoi>[];
    for (var i = 0; i < 4; i++) {
      final col = west + i % 2, row = north + i ~/ 2;
      pois.addAll(
        await source.pois([
          col * 360 / world - 180,
          latitude(row + 1),
          (col + 1) * 360 / world - 180,
          latitude(row),
        ]),
      );
    }
    return encode(tiles, pois);
  }

  Uint8List encode(List<Uint8List> tiles, List<MapPoi> places) {
    if (tiles.length != 4 || tiles.any((t) => t.length != 256 * 256 * 4)) {
      throw const FormatException();
    }
    final bytes = Uint8List(8198 + 32 * 24);
    bytes.setAll(0, [
      detail ? 2 : 1,
      west & 255,
      west >> 8,
      north & 255,
      north >> 8,
    ]);
    // Downsample the saved raster. Keep main roads and coastlines distinct
    // from local street outlines, with sparse hatching for water.
    final water = Uint8List(65536);
    for (var j = 0; j < 256; j++) {
      for (var i = 0; i < 256; i++) {
        final tile = tiles[(j >> 7) * 2 + (i >> 7)];
        final base = ((j & 127) * 512 + (i & 127) * 2) * 4;
        var sea = 0, street = 0, road = false;
        for (final offset in const [0, 4, 1024, 1028]) {
          final p = base + offset;
          final r = tile[p], g = tile[p + 1], b = tile[p + 2];
          if (b > r + 22 && g > r + 12) sea++;
          if (detail && r >= 250 && g >= 250 && b >= 240 && b < 255) street++;
          if ((r > 218 && g > 150 && r > b + 60) ||
              (r < 110 && g < 110 && b < 110)) {
            road = true;
          }
        }
        final pos = j * 256 + i;
        water[pos] = sea >= 2 ? 1 : 0;
        if (road ||
            street >= 2 ||
            (water[pos] == 1 && (i + 2 * j) % 9 == 0) ||
            (i > 0 && water[pos] != water[pos - 1]) ||
            (j > 0 && water[pos] != water[pos - 256])) {
          bytes[6 + pos ~/ 8] |= 1 << (pos % 8);
        }
      }
    }
    final bins = <int>{};
    final ids = <String>{};
    final sorted = [...places]
      ..sort((a, b) {
        int priority(MapPoi p) => switch (p.categoryName.toLowerCase()) {
          'settlement' => 0,
          'medical' => 1,
          'landmark' => 2,
          _ => 3,
        };
        final byType = priority(a).compareTo(priority(b));
        return byType != 0 ? byType : a.id.compareTo(b.id);
      });
    final chosen = <({int x, int y, List<int> name})>[];
    for (final poi in sorted) {
      final px = ((x(poi.point.longitude) * factor - west) * 128).floor();
      final py = ((y(poi.point.latitude) * factor - north) * 128).floor();
      if (px < 0 || py < 0 || px >= 256 || py >= 256 || !ids.add(poi.id)) {
        continue;
      }
      final name = <int>[];
      for (final rune in poi.name.trim().runes) {
        if (rune < 32 || rune == 127) continue;
        final part = utf8.encode(String.fromCharCode(rune));
        if (name.length + part.length > 21) break;
        name.addAll(part);
      }
      if (name.isEmpty || !bins.add((py ~/ 32) * 8 + px ~/ 32)) continue;
      chosen.add((x: px, y: py, name: name));
      if (chosen.length == 32) break;
    }
    chosen.sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
    bytes[5] = chosen.length;
    var end = 8198;
    for (final p in chosen) {
      bytes.setAll(end, [p.x, p.y, ...p.name]);
      end += 24;
    }
    final body = Uint8List.sublistView(bytes, 0, end);
    return Uint8List.fromList([...body, ...digestPrefix(body, 16)]);
  }
}

Iterable<List<int>> mapChunks(Uint8List data) sync* {
  for (var start = 0; start < data.length; start += 160) {
    final end = math.min(start + 160, data.length);
    yield [
      240,
      77,
      72,
      1,
      14,
      start & 255,
      start >> 8,
      end == data.length ? 1 : 0,
      ...data.sublist(start, end),
    ];
  }
}

bool mapAcknowledged(List<int> reply, int next) =>
    reply.length == 8 &&
    reply[0] == 240 &&
    reply[1] == 77 &&
    reply[2] == 72 &&
    reply[3] == 1 &&
    reply[4] == 14 &&
    reply[5] == 0 &&
    reply[6] + 256 * reply[7] == next;
