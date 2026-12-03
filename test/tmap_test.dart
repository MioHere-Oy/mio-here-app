import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:miohere_app/platform/tmap.dart';
import 'package:miohere_app/ui/map_poi_layout.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'TMAP adapter preserves Chinese names, missing tiles and owner lifetime',
    () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(TmapFile.channel, (call) async {
            calls.add(call.method);
            return switch (call.method) {
              'open' => {
                'id': 17,
                'metadata': <double>[102.4, 24.7, 103.1, 25.35, 10, 16, 878],
              },
              'pois' => <String>['42\t25.04\t102.71\t7\tmedical\t昆明市第一人民医院'],
              'tile' => null,
              _ => null,
            };
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(TmapFile.channel, null),
      );
      final map = await TmapFile.open('saved.tmap');
      final results = await map.pois([102.4, 24.7, 103.1, 25.35], query: '医院');
      expect(results.single.name, '昆明市第一人民医院');
      expect(results.single.categoryName, 'medical');
      expect(results.single.point, const LatLng(25.04, 102.71));
      expect(await map.tile(0, 0, 10), isNull);
      await map.close();
      await map.close();
      expect(await map.pois([0, 0, 1, 1]), isEmpty);
      expect(await map.tile(0, 0, 10), isNull);
      expect(calls, ['open', 'pois', 'tile', 'close']);
    },
  );
  test(
    'corrupt native package reports failure rather than yielding an empty map',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            TmapFile.channel,
            (call) async => throw PlatformException(
              code: 'TMAP',
              message: 'Invalid header CRC',
            ),
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(TmapFile.channel, null),
      );
      await expectLater(
        TmapFile.open('corrupt.tmap'),
        throwsA(isA<PlatformException>()),
      );
    },
  );
  test(
    'POI labels avoid overlapping on a narrow map and reveal facilities on zoom',
    () {
      MapCamera camera(double zoom) => MapCamera(
        crs: const Epsg3857(),
        center: const LatLng(25.04, 102.71),
        zoom: zoom,
        rotation: 0,
        nonRotatedSize: const Size(320, 600),
      );
      final places = [
        for (var i = 0; i < 20; i++)
          MapPoi(
            '$i',
            LatLng(25.04 + i * .00001, 102.71),
            1,
            'Place $i',
            categoryName: 'medical',
          ),
      ];
      expect(arrangeMapPois(places, camera(12)), isEmpty);
      expect(arrangeMapPois(places, camera(16)), hasLength(1));
      final town = MapPoi(
        'town',
        const LatLng(25.04, 102.71),
        2,
        'Kunming',
        categoryName: 'settlement',
      );
      expect(arrangeMapPois([town, ...places], camera(12)).single.id, 'town');
    },
  );
}
