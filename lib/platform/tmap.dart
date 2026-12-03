import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

class MapPoi {
  const MapPoi(
    this.id,
    this.point,
    this.category,
    this.name, {
    this.categoryName = '',
  });
  final String id, name;
  final LatLng point;
  final int category;
  final String categoryName;
}

/// One native owner, serialized on the platform's storage worker. No network calls.
class TmapFile {
  TmapFile._(this.id, this.metadata);
  static const channel = MethodChannel('miohere/tmap');
  final int id;
  final List<double> metadata;
  bool _closed = false;
  static Future<TmapFile> open(String path) async {
    final value = await channel.invokeMapMethod<String, Object?>('open', {
      'path': path,
    });
    if (value == null) throw const FormatException('No TMAP metadata');
    final m = (value['metadata'] as List)
        .map((v) => (v as num).toDouble())
        .toList();
    return TmapFile._(value['id'] as int, m);
  }

  Future<Uint8List?> tile(int x, int y, int z) async {
    if (_closed) return null;
    return channel.invokeMethod<Uint8List>('tile', {
      'id': id,
      'x': x,
      'y': y,
      'z': z,
    });
  }

  Future<List<MapPoi>> pois(List<double> bounds, {String? query}) async {
    if (_closed) return [];
    final rows = await channel.invokeListMethod<String>('pois', {
      'id': id,
      'bounds': bounds,
      'query': query,
    });
    return [for (final row in rows ?? <String>[]) _parse(row)];
  }

  static MapPoi _parse(String row) {
    final cells = row.split('\t');
    return MapPoi(
      cells[0],
      LatLng(double.parse(cells[1]), double.parse(cells[2])),
      int.parse(cells[3]),
      cells.skip(5).join('\t'),
      categoryName: cells[4],
    );
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await channel.invokeMethod<void>('close', {'id': id});
  }
}
