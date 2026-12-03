import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/recovery_credentials.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/ui/recovery_credentials_page.dart';
import 'package:miohere_app/ui/theme.dart';
import 'recovery_credentials_test.dart' as fixture;

class _DisplayCredentials extends RecoveryCredentials {
  _DisplayCredentials(this.entry) : super(fixture.MemoryVault());
  final RecoveryCredential entry;
  @override
  Future<List<RecoveryCredential>> list() async => [entry];
}

void main() {
  for (final language in ['en', 'fi']) {
    testWidgets(
      'recovery export and revoke dialogs fit narrow $language screens with large text',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 640);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final prepared = await tester.runAsync(
          () => RecoveryCredentials(
            fixture.MemoryVault(),
          ).ensure(fixture.info, fixture.proof),
        );
        final vault = _DisplayCredentials(prepared!);
        final locale = Locale(language), strings = UiStrings(Locale(language));
        await tester.pumpWidget(
          MaterialApp(
            theme: islandTheme(),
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
              ).copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: RecoveryCredentialsPage(credentials: vault),
          ),
        );
        await tester.pumpAndSettle();
        final export = find.text(strings.translate('Export encrypted file'));
        await tester.scrollUntilVisible(export, 150);
        await tester.ensureVisible(export);
        await tester.pumpAndSettle();
        await tester.tap(export);
        await tester.pumpAndSettle();
        expect(
          find.text(strings.translate('Protect recovery file')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        // Cancel avoids any external picker/server side effect in a layout test.
        final cancel = find.text(strings.translate('Cancel'));
        await tester.ensureVisible(cancel);
        await tester.pumpAndSettle();
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        final actions = find.byTooltip(strings.translate('Credential actions'));
        await tester.ensureVisible(actions);
        await tester.pumpAndSettle();
        await tester.tap(actions);
        await tester.pumpAndSettle();
        final revoke = find.text(
          strings.translate('Revoke recovery credential'),
        );
        await tester.ensureVisible(revoke);
        await tester.pumpAndSettle();
        await tester.tap(revoke);
        await tester.pumpAndSettle();
        expect(
          find.text(strings.translate('Revoke recovery credential?')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(cancel);
        await tester.pumpAndSettle();
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect((await vault.list()).length, 1);
      },
    );
  }
}
