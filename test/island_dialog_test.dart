import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/ui/island_components.dart';
import 'package:miohere_app/ui/theme.dart';

void main() {
  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets(
      'curved modal keeps centered title and readable content at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: islandTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => IslandDialog(
                      title: const Text('Replace institution key?'),
                      content: const Text(
                        'Confirm the institution key before subscribing. Keep the radio powered and nearby. This description remains readable when the phone uses large text.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () {},
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () {},
                          child: const Text('Replace and subscribe'),
                        ),
                      ],
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final title = find.text('Replace institution key?');
        expect(
          DefaultTextStyle.of(tester.element(title)).textAlign,
          TextAlign.center,
        );
        final dialog = tester.getRect(find.byType(AlertDialog));
        final titleRect = tester.getRect(title);
        expect(titleRect.center.dx, closeTo(dialog.center.dx, 1));
        expect(titleRect.left, greaterThan(dialog.left + 24));
        expect(titleRect.right, lessThan(dialog.right - 24));
        expect(find.text('Replace and subscribe'), findsOneWidget);
      },
    );
  }
}
