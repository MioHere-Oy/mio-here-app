import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:miohere_app/ui/shell.dart';
import 'package:miohere_app/ui/theme.dart';
import 'package:miohere_app/ui/island_components.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 1.5]) {
      testWidgets('Island shell at width $width and text scale $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final radio = Companion();
        final app = MioHere(radio, _Store());
        addTearDown(app.dispose);
        app.tags.add('hiking');
        app.selectedTags.add('hiking');
        app.joined.add('hiking');
        app.chat[tagChannel('hiking')] = [
          (
            sender: '0102030405060708',
            name: 'A long Finnish display name Äänekoski',
            text: 'Meet by the trail. Nähdään polun alussa!',
            outgoing: false,
            phoneTime: null,
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            theme: islandTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Shell(app: app, radio: radio),
          ),
        );
        expect(tester.takeException(), isNull);
        if (scale == 1) {
          expect(
            tester.getSize(find.byType(IslandTabs)).height,
            lessThanOrEqualTo(72),
          );
        }
        for (var index = 0; index < 5; index++) {
          final tab = find.byKey(ValueKey('island-tab-$index'));
          await tester.ensureVisible(tab);
          await tester.tap(tab);
          await tester.pumpAndSettle();
          expect(
            tester.widget<IslandTabs>(find.byType(IslandTabs)).selected,
            index,
          );
          expect(tester.takeException(), isNull);
          await tester.drag(find.byType(ListView).first, const Offset(0, -350));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        await tester.ensureVisible(find.byKey(const ValueKey('island-tab-1')));
        await tester.tap(find.byKey(const ValueKey('island-tab-1')));
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.text('hiking')),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('hiking'));
        await tester.pumpAndSettle();
        expect(
          find.text('Meet by the trail. Nähdään polun alussa!'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Ignore sender'), findsNothing);
        final avatar = find.byTooltip('Node details').first;
        await tester.ensureVisible(avatar);
        await tester.tap(avatar);
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Ignore sender'),
          180,
          scrollable: find
              .descendant(
                of: find.byType(ListView).first,
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await Scrollable.ensureVisible(
          tester.element(find.text('Ignore sender')),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ignore sender'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ignore node'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(
          find.text('Meet by the trail. Nähdään polun alussa!'),
          findsNothing,
        );
        expect(app.ignoredNodes.containsKey('0102030405060708'), isTrue);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

class _Store implements LocalStore {
  final _values = <String, Object>{};
  @override
  Future<int?> getInt(String key) async => _values[key] as int?;
  @override
  Future<String?> getString(String key) async => _values[key] as String?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      _values[key] as List<String>?;
  @override
  Future<void> setInt(String key, int value) async => _values[key] = value;
  @override
  Future<void> setString(String key, String value) async =>
      _values[key] = value;
  @override
  Future<void> setStringList(String key, List<String> value) async =>
      _values[key] = List.of(value);
}
