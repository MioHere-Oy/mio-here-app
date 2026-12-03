import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/ui/messaging_rules.dart';

class RulesStore implements LocalStore {
  final values = <String, String>{};
  @override
  Future<String?> getString(String key) async => values[key];
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'declining keeps draft and prevents action; acceptance persists',
    (tester) async {
      final store = RulesStore();
      final draft = TextEditingController(text: 'Unsent draft');
      var sent = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: [
                  TextField(controller: draft),
                  FilledButton(
                    onPressed: () async {
                      if (await ensureMessagingRules(context, store)) sent++;
                    },
                    child: const Text('Send test'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Send test'));
      await tester.pumpAndSettle();
      expect(sent, 0);
      expect(store.values, isEmpty);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(sent, 0);
      expect(draft.text, 'Unsent draft');
      await tester.tap(find.text('Send test'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Accept messaging rules'));
      await tester.pumpAndSettle();
      expect(sent, 1);
      expect(store.values[messagingRulesKey], 'accepted');
      await tester.tap(find.text('Send test'));
      await tester.pumpAndSettle();
      expect(sent, 2);
      expect(find.text('Messaging rules'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      draft.dispose();
    },
  );
}
