import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:miohere_app/main.dart' as application;
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/ui/message_bubble.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('capture actual iOS App pages in English and Finnish', (
    tester,
  ) async {
    Future<void> waitFor(Finder target) async {
      final deadline = DateTime.now().add(const Duration(seconds: 45));
      while (target.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(target, findsWidgets);
      // A consent dialog may be above an intentional sending spinner.
      await tester.pump(const Duration(milliseconds: 300));
    }

    Future<void> revealSetting(Finder target, {double delta = 300}) async {
      await tester.scrollUntilVisible(
        target,
        delta,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey(4)),
              matching: find.byType(Scrollable),
            )
            .first,
        maxScrolls: 30,
      );
      await tester.pumpAndSettle();
    }

    final root = await getApplicationDocumentsDirectory();
    final output = Directory('${root.path}/store-screenshots');
    await output.create(recursive: true);
    Future<void> capture(String name) async {
      // Let transient in-App alerts disappear before taking store media.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      final transient = find.byType(SnackBar).hitTestable();
      final deadline = DateTime.now().add(const Duration(seconds: 20));
      while (transient.evaluate().isNotEmpty &&
          DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(
        transient,
        findsNothing,
        reason: 'Store media must not hide the composer',
      );
      await tester.pumpAndSettle();
      final bytes = await binding.takeScreenshot(name);
      expect(bytes, isNotEmpty);
      await File('${output.path}/$name.png').writeAsBytes(bytes);
    }

    try {
      await application.main();
      await waitFor(find.byKey(const ValueKey('miohere-ready')));
      for (final language in ['en', 'fi']) {
        final finnish = language == 'fi';
        if (finnish) {
          await tester.tap(find.byKey(const ValueKey('island-tab-4')));
          await tester.pumpAndSettle();
          await revealSetting(find.text('English'), delta: -300);
          await tester.tap(find.text('English'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Suomi').last);
          await waitFor(find.text('Asetukset'));
        }
        await tester.tap(find.byKey(const ValueKey('island-tab-0')));
        await tester.pumpAndSettle();
        await capture('01-device-$language');

        await tester.tap(
          find.byTooltip(finnish ? 'Tagien lämpökartta' : 'Tag heatmap'),
        );
        await waitFor(find.byType(FlutterMap));
        final mapContext = tester.element(find.byType(FlutterMap));
        for (var step = 0; step < 2; step++) {
          await tester.tap(find.byTooltip(tr(mapContext, 'Zoom in')));
          await tester.pumpAndSettle();
        }
        // Capture real detailed Helsinki tiles only after native POIs appear.
        await waitFor(find.byIcon(Icons.place));
        await capture('02-helsinki-map-$language');
        // pageBack() looks for the English "Back" tooltip and fails in Finnish.
        await tester.tap(find.byType(BackButton).hitTestable());
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('island-tab-4')));
        await tester.pumpAndSettle();
        await capture('03-settings-$language');
        await revealSetting(find.text(finnish ? 'Esittelytila' : 'Demo mode'));
        await tester.tap(find.text(finnish ? 'Esittelytila' : 'Demo mode'));
        await waitFor(find.text(finnish ? 'Poistu esittelystä' : 'Exit demo'));
        await tester.tap(find.byKey(const ValueKey('island-tab-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('hiking'));
        await tester.pumpAndSettle();
        final chatContext = tester.element(find.byType(TextField).first);
        String label(String key) => tr(chatContext, key);
        await tester.enterText(
          find.byType(TextField),
          finnish ? 'Terveisiä Helsingistä! 🌿' : 'Hello from Helsinki! 🌿',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(label('Send')));
        await tester.pump(const Duration(milliseconds: 300));
        final acceptRules = find.text(label('Accept messaging rules'));
        // Every entry creates a fresh demo store, including rule acceptance.
        await waitFor(acceptRules.hitTestable());
        await tester.tap(acceptRules);
        await tester.pumpAndSettle();
        await waitFor(
          find.widgetWithText(MessageBubble, 'Demo reply: message received 🙂'),
        );
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        // This is the actual user-visible demo, including its permanent banner.
        await capture('04-demo-channel-$language');
        await tester.tap(
          find.text(finnish ? 'Poistu esittelystä' : 'Exit demo'),
        );
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    } catch (error, stack) {
      try {
        await binding.takeScreenshot('99-failure');
      } catch (captureError) {
        debugPrint('Failure screenshot unavailable: $captureError');
      }
      Error.throwWithStackTrace(error, stack);
    }
  }, skip: !Platform.isIOS);
}
