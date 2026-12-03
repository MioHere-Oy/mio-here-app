import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/ui/startup_page.dart';
import 'package:miohere_app/ui/theme.dart';

void main() {
  testWidgets(
    'startup keeps logo and loading visible until initialization completes once',
    (tester) async {
      final ready = Completer<void>();
      var calls = 0;
      Widget root() => MaterialApp(
        theme: islandTheme(),
        home: StartupGate(
          initialize: () {
            calls++;
            return ready.future;
          },
          builder: (_) => const Scaffold(body: Text('Ready content')),
        ),
      );
      await tester.pumpWidget(root());
      await tester.pump();
      expect(find.text('MioHere'), findsOneWidget);
      expect(find.text('Loading MioHere…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Ready content'), findsNothing);
      await tester.pumpWidget(root());
      expect(calls, 1);
      ready.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Ready content'), findsOneWidget);
      expect(find.text('Loading MioHere…'), findsNothing);
    },
  );
  testWidgets(
    'startup failure is friendly and can retry without raw exception text',
    (tester) async {
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: islandTheme(),
          home: StartupGate(
            initialize: () async {
              if (++calls == 1) throw StateError('PRIVATE INTERNAL DETAILS');
            },
            builder: (_) => const Scaffold(body: Text('Ready content')),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text('MioHere could not finish loading. Please try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('PRIVATE INTERNAL'), findsNothing);
      await tester.tap(find.text('Try again'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 2);
      expect(find.text('Ready content'), findsOneWidget);
    },
  );
}
