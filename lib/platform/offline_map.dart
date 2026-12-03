import 'dart:convert';
import 'dart:async';
import 'tmap.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

class MapFeature {
  MapFeature(this.kind, this.name, this.points);
  final String kind;
  final String name;
  final List<LatLng> points;
}

class LocalMap {
  LocalMap({
    required this.name,
    required this.attribution,
    required this.bounds,
    this.features = const [],
    this.database,
    this.tmap,
    this.minZoom = 8,
    this.maxZoom = 18,
  });
  final String name;
  final String attribution;

  /// west, south, east, north (WGS84)
  final List<double> bounds;
  final List<MapFeature> features;
  final Database? database;
  final TmapFile? tmap;
  bool get raster => database != null || tmap != null;

  static Future<LocalMap> nativeTmap(String path, {String? displayName}) async {
    final file = await TmapFile.open(path);
    return LocalMap(
      name:
          displayName ??
          (path == '@bundled'
              ? 'Helsinki · TMAP offline'
              : File(path).uri.pathSegments.last),
      attribution: "© OpenStreetMap contributors · ODbL 1.0",
      bounds: file.metadata.take(4).toList(),
      minZoom: file.metadata[4],
      maxZoom: file.metadata[5],
      tmap: file,
    );
  }

  Future<Uint8List?> readTile(int x, int y, int z) async =>
      tmap != null ? tmap!.tile(x, y, z) : tile(x, y, z);
  final double minZoom;
  final double maxZoom;
  LatLng get center =>
      LatLng((bounds[1] + bounds[3]) / 2, (bounds[0] + bounds[2]) / 2);

  static List<double> checkedBounds(Object? value) {
    if (value is! List || value.length != 4 || value.any((v) => v is! num)) {
      throw const FormatException(
        'Map bounds must contain west, south, east, north',
      );
    }
    final b = value.map((v) => (v as num).toDouble()).toList();
    if (b.any((v) => !v.isFinite) ||
        b[0] < -180 ||
        b[2] > 180 ||
        b[1] < -85 ||
        b[3] > 85 ||
        b[0] >= b[2] ||
        b[1] >= b[3]) {
      throw const FormatException('Invalid map coverage bounds');
    }
    return b;
  }

  factory LocalMap.vector(String text) {
    final data = jsonDecode(text) as Map;
    final bounds = checkedBounds(data['bounds']);
    if (data['schema'] != 1 ||
        data['name'] is! String ||
        data['attribution'] is! String ||
        data['features'] is! List ||
        (data['features'] as List).isEmpty ||
        (data['features'] as List).length > 100000) {
      throw const FormatException('Invalid MioHere vector map');
    }
    var pointCount = 0;
    final features = <MapFeature>[];
    for (final item in data['features']) {
      final points = <LatLng>[];
      if (item['kind'] is! String ||
          item['name'] is! String ||
          item['points'] is! List) {
        throw const FormatException('Invalid map feature');
      }
      for (final p in item['points']) {
        if (++pointCount > 2000000 ||
            p is! List ||
            p.length != 2 ||
            p[0] is! num ||
            p[1] is! num) {
          throw const FormatException('Invalid map geometry');
        }
        final lat = (p[0] as num).toDouble(), lon = (p[1] as num).toDouble();
        if (!lat.isFinite ||
            !lon.isFinite ||
            lat.abs() > 85 ||
            lon.abs() > 180) {
          throw const FormatException('Invalid map coordinates');
        }
        points.add(LatLng(lat, lon));
      }
      if (points.isNotEmpty) {
        features.add(MapFeature(item['kind'], item['name'], points));
      }
    }
    return LocalMap(
      name: data['name'],
      attribution: data['attribution'],
      bounds: bounds,
      features: features,
    );
  }

  factory LocalMap.mbtiles(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA query_only = ON');
      db.execute('PRAGMA trusted_schema = OFF');
      final metadata = <String, String>{
        for (final row in db.select('SELECT name, value FROM metadata'))
          row['name'] as String: row['value'].toString(),
      };
      if (!{'png', 'jpg', 'jpeg', 'webp'}.contains(metadata['format'])) {
        throw const FormatException(
          'Select raster MBTiles (PNG, JPEG or WebP). Vector PBF is not supported.',
        );
      }
      if (metadata['scheme'] != null && metadata['scheme'] != 'tms') {
        throw const FormatException(
          'MBTiles must use the standard TMS row order',
        );
      }
      final bounds = checkedBounds(
        metadata['bounds']?.split(',').map(double.parse).toList(),
      );
      final range = db
          .select(
            'SELECT MIN(zoom_level) AS lo, MAX(zoom_level) AS hi FROM tiles',
          )
          .single;
      final lo = range['lo'], hi = range['hi'];
      if (lo is! int || hi is! int || lo < 0 || hi > 22 || lo > hi) {
        throw const FormatException('MBTiles has no usable tiles');
      }
      db.select('SELECT tile_data FROM tiles LIMIT 1');
      return LocalMap(
        name: metadata['name'] ?? File(path).uri.pathSegments.last,
        attribution:
            metadata['attribution'] ??
            'Imported map · attribution not supplied',
        bounds: bounds,
        database: db,
        minZoom: lo.toDouble(),
        maxZoom: hi.toDouble(),
      );
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  Uint8List? tile(int x, int y, int z) {
    if (z < 0 || z > 22 || x < 0 || y < 0 || x >= 1 << z || y >= 1 << z) {
      return null;
    }
    final rows = database!.select(
      'SELECT tile_data FROM tiles WHERE zoom_level = ? AND tile_column = ? AND tile_row = ? LIMIT 1',
      [z, x, (1 << z) - 1 - y],
    );
    return rows.isEmpty ? null : rows.single['tile_data'] as Uint8List;
  }

  void dispose() {
    database?.close();
    final native = tmap;
    if (native != null) unawaited(native.close());
  }
}

class OfflineMaps {
  static const bundledAsset = 'assets/maps/helsinki.json';
  Future<LocalMap> bundled() async => (Platform.isAndroid || Platform.isIOS)
      ? LocalMap.nativeTmap('@bundled')
      : compute(LocalMap.vector, await rootBundle.loadString(bundledAsset));

  Future<LocalMap> open() async {
    final prefs = await SharedPreferences.getInstance();
    final fileName = prefs.getString('offline-map-file');
    if (fileName == null) return bundled();
    if (!RegExp(r'^map-[0-9]+\.(json|mbtiles|tmap)$').hasMatch(fileName)) {
      throw const FormatException('Invalid saved map path');
    }
    final root = await getApplicationSupportDirectory();
    final file = File('${root.path}/maps/$fileName');
    if (fileName.endsWith('.tmap')) {
      return LocalMap.nativeTmap(
        file.path,
        displayName: prefs.getString('offline-map-name'),
      );
    }
    return fileName.endsWith('.mbtiles')
        ? LocalMap.mbtiles(file.path)
        : compute(LocalMap.vector, await file.readAsString());
  }

  Future<LocalMap> import(String path) async {
    final source = File(path);
    final native = path.toLowerCase().endsWith('.tmap');
    final raster = path.toLowerCase().endsWith('.mbtiles');
    final length = await source.length();
    if (length == 0 ||
        length >
            ((raster || native) ? 2 * 1024 * 1024 * 1024 : 32 * 1024 * 1024)) {
      throw const FormatException(
        'Map is empty or too large (2 GiB TMAP or MBTiles / 32 MiB JSON limit)',
      );
    }
    final root = await getApplicationSupportDirectory();
    final folder = await Directory('${root.path}/maps').create(recursive: true);
    final name =
        'map-${DateTime.now().microsecondsSinceEpoch}.${native
            ? 'tmap'
            : raster
            ? 'mbtiles'
            : 'json'}';
    final file = await source.copy('${folder.path}/$name');
    LocalMap? result;
    try {
      result = native
          ? await LocalMap.nativeTmap(
              file.path,
              displayName: source.uri.pathSegments.last,
            )
          : raster
          ? LocalMap.mbtiles(file.path)
          : await compute(LocalMap.vector, await file.readAsString());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('offline-map-file', name);
      await prefs.setString('offline-map-name', source.uri.pathSegments.last);
      return result!;
    } catch (_) {
      result?.dispose();
      await file.delete();
      rethrow;
    }
  }

  Future<LocalMap> useBundled() async {
    await (await SharedPreferences.getInstance()).remove('offline-map-file');
    return bundled();
  }
}
