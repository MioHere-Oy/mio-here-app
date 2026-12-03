import 'package:miohere_app/ui/heatmap_layer.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/domain/tag_heatmap.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/offline_map.dart';
import 'package:miohere_app/ui/offline_map_page.dart';
import 'package:latlong2/latlong.dart';

LocalMap fixture(String name, List<double> bounds) => LocalMap(
  name: name,
  attribution: 'Test map',
  bounds: bounds,
  features: [
    MapFeature('primary', '', [
      LatLng(bounds[1], bounds[0]),
      LatLng(bounds[3], bounds[2]),
    ]),
  ],
);

class Maps extends OfflineMaps {
  @override
  Future<LocalMap> open() async =>
      fixture('First local map', [100, 20, 110, 30]);
  @override
  Future<LocalMap> useBundled() async =>
      fixture('Replacement local map', [10, 40, 20, 50]);
}

void main() {
  testWidgets(
    'tag heatmap renders coarse areas and explains privacy without node markers',
    (tester) async {
      final app = MioHere(Companion(), HeatStore());
      addTearDown(app.dispose);
      app.tags.add('hiking');
      app.heatmap.observe('test-node', 1, HeatCell.fromPosition(25, 105), [
        'hiking',
      ], DateTime.now());
      await tester.pumpWidget(
        MaterialApp(
          home: OfflineMapPage(
            app: app,
            maps: Maps(),
            radioPosition: const LatLng(25, 105),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Tag heatmap'), findsWidgets);
      expect(find.textContaining('1 active area'), findsOneWidget);
      expect(find.textContaining('1 km minimum'), findsOneWidget);
      expect(find.byTooltip('Stored radio position'), findsNothing);
      expect(find.text('test-node'), findsNothing);
      expect(find.byType(TagHeatLayer), findsOneWidget);
      await tester.tap(find.byTooltip('Heatmap privacy'));
      await tester.pumpAndSettle();
      expect(find.textContaining('protect your privacy'), findsOneWidget);
      expect(app.contributeHeatmap, isFalse);
      expect(find.textContaining('off by default'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'switching offline maps resets camera instead of retaining the previous region',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: OfflineMapPage(maps: Maps())));
      await tester.pumpAndSettle();
      expect(find.textContaining('First local map'), findsOneWidget);
      expect(
        tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera
            .center,
        const LatLng(25, 105),
      );
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Use bundled Helsinki map'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Replacement local map'), findsOneWidget);
      expect(
        tester
            .widget<FlutterMap>(find.byType(FlutterMap))
            .mapController!
            .camera
            .center,
        const LatLng(45, 15),
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class HeatStore implements LocalStore {
  final values = <String, Object>{};
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<int?> getInt(String key) async => values[key] as int?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] as List<String>?;
  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = List.of(value);
  }
}
