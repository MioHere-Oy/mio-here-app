import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import '../platform/tmap.dart';

List<MapPoi> arrangeMapPois(List<MapPoi> found, MapCamera camera) {
  final candidates = found
      .where((p) => camera.zoom >= 13 || p.categoryName == 'settlement')
      .toList();
  candidates.sort((a, b) {
    final category = (a.categoryName == 'settlement' ? 0 : 1).compareTo(
      b.categoryName == 'settlement' ? 0 : 1,
    );
    if (category != 0) return category;
    return (camera.latLngToScreenOffset(a.point) -
            camera.nonRotatedSize.center(Offset.zero))
        .distanceSquared
        .compareTo(
          (camera.latLngToScreenOffset(b.point) -
                  camera.nonRotatedSize.center(Offset.zero))
              .distanceSquared,
        );
  });
  final occupied = <Rect>[];
  final retained = <MapPoi>[];
  for (final p in candidates) {
    final point = camera.latLngToScreenOffset(p.point);
    final rect = Rect.fromCenter(center: point, width: 156, height: 58);
    if (rect.left < 4 ||
        rect.right > camera.nonRotatedSize.width - 60 ||
        rect.top < 4 ||
        rect.bottom > camera.nonRotatedSize.height - 70) {
      continue;
    }
    if (occupied.any((r) => r.overlaps(rect))) continue;
    occupied.add(rect);
    retained.add(p);
    if (retained.length >= 60) break;
  }
  return retained;
}
