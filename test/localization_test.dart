import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/l10n/fi.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:miohere_app/protocol/institutions.dart';
import 'package:miohere_app/ui/shell.dart';

void main() {
  test(
    'all extracted UI templates have Finnish translations and matching placeholders',
    () {
      final keys =
          (jsonDecode(File('lib/l10n/ui_keys.json').readAsStringSync()) as List)
              .cast<String>();
      for (final key in keys) {
        expect(finnish.containsKey(key), isTrue, reason: key);
        final source = RegExp(
          r'\{\d+\}',
        ).allMatches(key).map((m) => m[0]).toList()..sort();
        final translated = RegExp(
          r'\{\d+\}',
        ).allMatches(finnish[key]!).map((m) => m[0]).toList()..sort();
        expect(translated, source, reason: key);
      }
    },
  );
  test(
    'language preference persists and overrides the phone language',
    () async {
      final store = Memory();
      final language = LanguageController(
        store,
        systemLocale: const Locale('fi'),
      );
      expect(language.value.languageCode, 'fi');
      await language.select('en');
      final next = LanguageController(store, systemLocale: const Locale('fi'));
      await next.load();
      expect(next.value.languageCode, 'en');
      await next.select('fi');
      final restored = LanguageController(
        store,
        systemLocale: const Locale('en'),
      );
      await restored.load();
      expect(restored.value.languageCode, 'fi');
      language.dispose();
      next.dispose();
      restored.dispose();
    },
  );
  test(
    'raw data inserted into a translated template is never translated or substituted twice',
    () {
      const strings = UiStrings(Locale('fi'));
      expect(
        strings.translate('{0} ({1})', ['Settings {1}', 'raw']),
        'Settings {1} (raw)',
      );
      expect(
        strings.translate('Node {0}', ['0123456789abcdef']),
        'Solmu 0123456789abcdef',
      );
    },
  );
  testWidgets(
    'switching language preserves navigation and leaves institution content unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1050);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = Memory(),
          language = LanguageController(
            Memory(),
            systemLocale: const Locale('en'),
          );
      final radio = Companion(), app = MioHere(Companion(), store);
      addTearDown(app.dispose);
      addTearDown(language.dispose);
      final org = Institution.readDirectory(
        jsonEncode({
          'version': 1,
          'institutions': [
            {
              'id': 'test',
              'name': 'Settings',
              'description': 'Battery',
              'root_public_key': '01' * 32,
              'publishers': [],
            },
          ],
        }),
      ).single;
      app.trusted[org.id] = org;
      app.followed.add(org.id);
      await tester.pumpWidget(appRoot(language, app, radio));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('island-tab-3')));
      await tester.tap(find.byKey(const ValueKey('island-tab-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('language-en')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suomi').last);
      await tester.pumpAndSettle();
      expect(find.text('Kieli'), findsOneWidget);
      expect(find.text('Asetukset'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('island-tab-2')));
      await tester.tap(find.byKey(const ValueKey('island-tab-2')));
      await tester.pumpAndSettle();
      expect(find.text('Settings'), findsOneWidget);
      await tester.ensureVisible(find.text('Settings'));
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Kanavan esittely'), findsOneWidget);
      expect(find.text('Battery'), findsOneWidget);
      expect(find.text('Tietoja kanavasta'), findsOneWidget);
    },
  );
  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets(
      'Finnish pairing dialog fits a narrow screen at text scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final language = LanguageController(
          Memory(),
          systemLocale: const Locale('fi'),
        );
        final radio = Companion(),
            app = MioHere(Companion(), Memory())
              ..savedRadios['test'] = 'Test T9';
        addTearDown(app.dispose);
        addTearDown(language.dispose);
        await tester.pumpWidget(appRoot(language, app, radio, scale: scale));
        await tester.pumpAndSettle();
        if (find.byTooltip('Radion toiminnot').evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            find.byTooltip('Radion toiminnot'),
            200,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
        }
        await Scrollable.ensureVisible(
          tester.element(find.byTooltip('Radion toiminnot')),
          alignment: .5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Radion toiminnot'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Muodosta pari uudelleen'));
        await tester.pumpAndSettle();
        expect(find.text('Muodosta radiopari uudelleen'), findsOneWidget);
        expect(find.text('Peruuta'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Widget appRoot(
  LanguageController language,
  MioHere app,
  Companion radio, {
  double scale = 1,
}) => AppLanguage(
  controller: language,
  child: ValueListenableBuilder<Locale>(
    valueListenable: language,
    builder: (_, locale, _) => MaterialApp(
      locale: locale,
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
      home: Shell(app: app, radio: radio),
    ),
  ),
);

class Memory implements LocalStore {
  final values = <String, Object>{};
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] as List<String>?;
  @override
  Future<int?> getInt(String key) async => values[key] as int?;
  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = List.of(value);
  }

  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }
}
