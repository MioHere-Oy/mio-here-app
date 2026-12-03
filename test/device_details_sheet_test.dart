import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/ui/device_details_sheet.dart';
import 'package:miohere_app/ui/theme.dart';

void main() {
  for (final language in ['en', 'fi']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('device actions align at 320px in $language, scale $scale', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 740);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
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
            home: Scaffold(
              body: DeviceDetailsSheet(
                name: 'MioHere Card',
                hardware: 'MioHere Card',
                firmware: 'MioHere-0.8.1',
                publicKey: '70' * 32,
                onRefresh: () {},
                onUnpair: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final title = find.text(
          language == 'en' ? 'Device details' : 'Laitteen tiedot',
        );
        expect(tester.getCenter(title).dx, closeTo(160, 1));
        final primary = find.byType(FilledButton),
            secondary = find.byType(OutlinedButton);
        await Scrollable.ensureVisible(tester.element(secondary), alignment: 1);
        await tester.pumpAndSettle();
        final a = tester.getRect(primary), b = tester.getRect(secondary);
        expect(a.left, closeTo(b.left, .1));
        expect(a.width, closeTo(b.width, .1));
        expect(a.width, closeTo(280, .1));
        expect(b.top - a.bottom, greaterThanOrEqualTo(14));
        expect(tester.takeException(), isNull);
      });
    }
  }
}
