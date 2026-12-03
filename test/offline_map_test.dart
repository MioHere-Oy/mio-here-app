import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/offline_map.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('bundled Kunming map has real streets, water and places in WGS84', () {
    final map = LocalMap.vector(
      File('assets/maps/kunming.json').readAsStringSync(),
    );
    expect(map.name, contains('Kunming'));
    expect(map.features.length, greaterThan(30000));
    expect(
      map.features.where((f) => f.kind == 'water').length,
      greaterThan(100),
    );
    expect(
      map.features.any((f) => f.kind == 'place' && f.name.contains('昆明')),
      isTrue,
    );
    expect(map.bounds[0], lessThan(102.71));
    expect(map.bounds[2], greaterThan(102.71));
    expect(map.bounds[1], lessThan(24.99));
    expect(map.bounds[3], greaterThan(24.99));
    for (final f in map.features) {
      for (final point in f.points) {
        expect(point.latitude.abs(), lessThanOrEqualTo(85));
        expect(point.longitude.abs(), lessThanOrEqualTo(180));
      }
    }
  });

  test(
    'vector imports reject empty maps, inverted bounds and invalid geometry',
    () {
      final base = <String, dynamic>{
        'schema': 1,
        'name': 'test',
        'attribution': 'test',
        'bounds': [100, 20, 110, 30],
        'features': [
          {
            'kind': 'place',
            'name': 'test',
            'points': [
              [25, 105],
            ],
          },
        ],
      };
      LocalMap.vector(jsonEncode(base));
      expect(
        () => LocalMap.vector(jsonEncode({...base, 'features': []})),
        throwsFormatException,
      );
      expect(
        () => LocalMap.vector(
          jsonEncode({
            ...base,
            'bounds': [110, 20, 100, 30],
          }),
        ),
        throwsFormatException,
      );
      expect(
        () => LocalMap.vector(
          jsonEncode({
            ...base,
            'features': [
              {
                'kind': 'place',
                'name': 'bad',
                'points': [
                  [95, 105],
                ],
              },
            ],
          }),
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'raster MBTiles uses TMS row inversion and reports missing tiles locally',
    () {
      final folder = Directory.systemTemp.createTempSync('ihere-mbtiles-');
      final path = '${folder.path}/test.mbtiles';
      final db = sqlite3.open(path);
      db.execute('CREATE TABLE metadata(name TEXT, value TEXT)');
      db.execute(
        'CREATE TABLE tiles(zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, tile_data BLOB)',
      );
      db.execute('INSERT INTO metadata VALUES (?,?)', ['name', 'Offline test']);
      db.execute('INSERT INTO metadata VALUES (?,?)', ['format', 'png']);
      db.execute('INSERT INTO metadata VALUES (?,?)', [
        'bounds',
        '-180,-85,180,85',
      ]);
      db.execute('INSERT INTO tiles VALUES (2,1,3,?)', [
        Uint8List.fromList([1, 2, 3]),
      ]);
      db.close();
      final map = LocalMap.mbtiles(path);
      expect(map.tile(1, 0, 2), [1, 2, 3]);
      expect(map.tile(1, 3, 2), isNull);
      expect(map.tile(-1, 0, 2), isNull);
      expect(map.minZoom, 2);
      map.dispose();
      final vector = sqlite3.open(path);
      vector.execute("UPDATE metadata SET value='pbf' WHERE name='format'");
      vector.close();
      expect(() => LocalMap.mbtiles(path), throwsFormatException);
      File(path).deleteSync();
      folder.deleteSync();
    },
  );
}
