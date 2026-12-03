import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:miohere_app/protocol/business_settings.dart';
import 'package:miohere_app/ui/advanced_settings_page.dart';
import 'package:miohere_app/ui/theme.dart';

class _Radio extends Companion {
  _Radio() {
    firmware = 'MioHere-0.9.0';
  }
  bool fail = false;
  int saves = 0;
  RadioBusinessSettings stored = RadioBusinessSettings.defaults;
  @override
  Uint8List? get publicKey => Uint8List(32);
  @override
  String? get connectedId => 'bench';
  @override
  bool get businessReady => true;
  @override
  Future<RadioBusinessSettings> readBusinessSettings() async => stored;
  @override
  Future<RadioBusinessSettings> saveBusinessSettings(
    RadioBusinessSettings value,
  ) async {
    saves++;
    if (fail) {
      throw StateError(
        'The radio could not save or confirm these business settings. Reconnect and try again.',
      );
    }
    return stored = value;
  }
}

class _Store implements LocalStore {
  final values = <String, Object>{};
  @override
  Future<int?> getInt(String k) async => values[k] as int?;
  @override
  Future<String?> getString(String k) async => values[k] as String?;
  @override
  Future<List<String>?> getStringList(String k) async =>
      values[k] as List<String>?;
  @override
  Future<void> setInt(String k, int v) async {
    values[k] = v;
  }

  @override
  Future<void> setString(String k, String v) async {
    values[k] = v;
  }

  @override
  Future<void> setStringList(String k, List<String> v) async {
    values[k] = v;
  }
}

Future<void> _open(
  WidgetTester tester,
  _Radio radio, {
  String language = 'en',
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(320, 850);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final app = MioHere(radio, _Store())..advancedMode = true;
  addTearDown(app.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: islandTheme(),
      locale: Locale(language),
      supportedLocales: UiStrings.supported,
      localizationsDelegates: const [
        UiStrings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: AdvancedSettingsPage(
        app: app,
        radio: radio,
        onUpdate: () async {},
        onRestart: () async {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final language in ['en', 'fi']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('advanced fields fit 320px in $language at scale $scale', (
        tester,
      ) async {
        await _open(tester, _Radio(), language: language, scale: scale);
        for (var i = 0; i < 7; i++) {
          expect(tester.takeException(), isNull);
          await tester.drag(find.byType(ListView), const Offset(0, -600));
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'invalid hop count is not sent and a failed save is not confirmed',
    (tester) async {
      final radio = _Radio();
      await _open(tester, radio);
      await tester.enterText(find.byType(TextFormField).first, '0');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(
        tester.element(find.text('Save to radio')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to radio'));
      await tester.pumpAndSettle();
      expect(radio.saves, 0);
      await Scrollable.ensureVisible(
        tester.element(find.byType(TextFormField).first),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, '8');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      radio.fail = true;
      await Scrollable.ensureVisible(
        tester.element(find.text('Save to radio')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to radio'));
      await tester.pumpAndSettle();
      expect(radio.saves, 1);
      expect(radio.stored, RadioBusinessSettings.defaults);
      expect(
        find.text('Settings saved and confirmed by the radio'),
        findsNothing,
      );
      radio.fail = false;
      await Scrollable.ensureVisible(
        tester.element(find.text('Save to radio')),
        alignment: .5,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save to radio'));
      await tester.pumpAndSettle();
      expect(radio.stored.floodMaxHops, 8);
      expect(
        find.text('Settings saved and confirmed by the radio'),
        findsOneWidget,
      );
    },
  );
}
