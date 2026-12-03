import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:miohere_app/platform/tmap.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'bundled Helsinki TMAP supplies real tiles, POIs and UTF-8 search',
    (tester) async {
      final map = await TmapFile.open('@bundled');
      try {
        final m = map.metadata;
        expect(m, hasLength(7));
        expect(m[0], lessThan(m[2]));
        expect(m[1], lessThan(m[3]));
        expect(m[6], greaterThan(0));
        expect(m[0], lessThan(24.94));
        expect(m[2], greaterThan(24.94));
        expect(m[1], lessThan(60.17));
        expect(m[3], greaterThan(60.17));
        final bounds = m.take(4).toList();
        final rows = await map.pois(bounds);
        expect(rows, isNotEmpty);
        final named = rows.firstWhere((p) => p.name.runes.any((r) => r > 127));
        final results = await map.pois(bounds, query: named.name);
        expect(results.any((p) => p.name == named.name), isTrue);
        expect(named.name, isNot(contains('\uFFFD')));

        final z = m[4].toInt();
        final n = math.pow(2, z).toDouble();
        final lon = (m[0] + m[2]) / 2;
        final lat = (m[1] + m[3]) / 2 * math.pi / 180;
        final x = ((lon + 180) / 360 * n).floor();
        final y =
            ((1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) /
                    2 *
                    n)
                .floor();
        final png = await map.tile(x, y, z);
        expect(png, isNotNull);
        final codec = await ui.instantiateImageCodec(png!);
        try {
          final frame = await codec.getNextFrame();
          expect(frame.image.width, 256);
          expect(frame.image.height, 256);
          frame.image.dispose();
        } finally {
          codec.dispose();
        }
        await expectLater(
          map.pois([double.nan, m[1], m[2], m[3]]),
          throwsA(isA<PlatformException>()),
        );
      } finally {
        await map.close();
      }
      await expectLater(
        TmapFile.channel.invokeMethod<Object?>('tile', {
          'id': map.id,
          'z': 10,
          'x': 0,
          'y': 0,
        }),
        throwsA(isA<PlatformException>()),
      );
    },
    skip: !Platform.isIOS && !Platform.isAndroid,
  );

  testWidgets(
    'native TMAP rejects a malformed imported container',
    (tester) async {
      final root = await getTemporaryDirectory();
      final file = File('${root.path}/miohere-invalid-map.tmap');
      await file.writeAsBytes(List<int>.filled(1024, 0));
      try {
        await expectLater(
          TmapFile.open(file.path),
          throwsA(isA<PlatformException>()),
        );
      } finally {
        await file.delete();
      }
    },
    skip: !Platform.isIOS && !Platform.isAndroid,
  );
}
