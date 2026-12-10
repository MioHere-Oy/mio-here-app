import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/application/demo_session.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'package:miohere_app/ui/shell.dart';
import 'package:miohere_app/ui/theme.dart';

// Isolated presentation fixture, not evidence of a physical Card connection.
class StoreCardRadio extends DemoRadio {
  StoreCardRadio() {
    hardware = 'MioHere Card';
  }
  @override
  String get name => 'MioHere Card';
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'capture normal Card presentation on Android in English and Finnish',
    (tester) async {
      await binding.convertFlutterSurfaceToImage();
      for (final language in ['en', 'fi']) {
        final fi = language == 'fi';
        final radio = StoreCardRadio();
        final app = MioHere(radio, DemoStore());
        await app.load();
        for (final tag in ['hiking', 'coffee', 'makers']) {
          await app.addTag(tag);
          await app.allowTag(tag);
        }
        await app.setupRadio();
        await app.receiveNodeIdentity(
          NodeIdentity(radio.peerId, 1, radio.peerKey, [
            'hiking',
            'coffee',
          ], avatarId: 7),
        );
        app.chat[tagChannel('hiking')] = [
          (
            sender: radio.peerId,
            name: nodeLabel(radio.peerId),
            text: fi ? 'Terveisiä Helsingistä! 🌿' : 'Hello from Helsinki! 🌿',
            outgoing: false,
            phoneTime: DateTime.now().millisecondsSinceEpoch,
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(language),
            debugShowCheckedModeBanner: false,
            theme: islandTheme(),
            locale: Locale(language),
            supportedLocales: UiStrings.supported,
            localizationsDelegates: const [
              UiStrings.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Shell(app: app, radio: radio, directoryUrl: ''),
          ),
        );
        await tester.pumpAndSettle();
        Future<void> capture(String page) async {
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();
          expect(
            find
                .textContaining(RegExp('demo', caseSensitive: false))
                .hitTestable(),
            findsNothing,
          );
          expect(find.text('Esittelytila').hitTestable(), findsNothing);
          expect(find.textContaining('MioHere T9'), findsNothing);
          await binding.takeScreenshot('$page-$language');
        }

        expect(find.textContaining('MioHere Card'), findsWidgets);
        await capture('01-device');
        await tester.tap(find.byKey(const ValueKey('island-tab-1')));
        await tester.pumpAndSettle();
        await capture('02-tags');
        await tester.tap(find.text('hiking'));
        await tester.pumpAndSettle();
        await capture('03-channel');
        await tester.tap(find.byType(BackButton).hitTestable());
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('island-tab-4')));
        await tester.pumpAndSettle();
        await capture('04-settings');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        app.dispose();
        radio.close();
      }
    },
    skip: !Platform.isAndroid,
  );
}
