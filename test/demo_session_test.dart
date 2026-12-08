import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:miohere_app/ui/demo_page.dart';
import 'package:miohere_app/ui/theme.dart';
import 'package:miohere_app/application/demo_session.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/ui/message_bubble.dart';

void main() {
  testWidgets(
    'demo stays labelled on nested pages and exits without native services',
    (tester) async {
      final semantics = tester.ensureSemantics();
      PackageInfo.setMockInitialValues(
        appName: 'MioHere',
        packageName: 'org.ihere.ihere_app',
        version: '0.16.2',
        buildNumber: '33',
        buildSignature: '',
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: islandTheme(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const DemoPage()),
                ),
                child: const Text('Open demo'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open demo'));
      await tester.pumpAndSettle();
      expect(find.text('Demo mode'), findsOneWidget);
      expect(find.textContaining('No radio transmission'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('island-tab-4')));
      await tester.pumpAndSettle();
      expect(find.text('Device recovery credentials'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Privacy policy'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Privacy policy'));
      await tester.pumpAndSettle();
      expect(find.text('Demo mode'), findsOneWidget);
      expect(find.text('Exit demo'), findsOneWidget);
      expect(find.bySemanticsLabel('Exit demo'), findsOneWidget);
      await tester.tap(find.text('Exit demo'));
      await tester.pumpAndSettle();
      expect(find.text('Open demo'), findsOneWidget);
      expect(find.text('Demo mode'), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );
  test(
    'demo replies use isolated channel and private delivery paths',
    () async {
      final session = await DemoSession.create();
      addTearDown(session.dispose);
      final app = session.app;
      expect(app.isDemo, isTrue);
      expect(session.radio.name, 'MioHere Card (DEMO)');
      expect(session.radio.hardware, 'MioHere Card (DEMO)');
      expect(session.radio.firmware, 'MioHere-0.11.1');
      expect(app.online, isTrue);
      expect(app.heardPeerCount('hiking'), 1);
      expect(app.nodeAvatarId(session.radio.peerId), 7);
      await app.sendTag('hiking', 'Demo test');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(app.chat[tagChannel('hiking')]!.last.text, contains('Demo reply'));
      final conversation = await app.openPrivateConversation(
        session.radio.peerId,
        sourceTag: 'hiking',
      );
      await app.sendPrivate(conversation, 'Demo private test');
      await Future<void>.delayed(const Duration(milliseconds: 800));
      expect(conversation.messages.first.delivery, DirectDelivery.delivered);
      expect(conversation.messages.last.outgoing, isFalse);
      expect(conversation.sourceTag, 'hiking');
    },
  );
  testWidgets('demo channel send accepts rules and shows the simulated reply', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(440, 956);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    PackageInfo.setMockInitialValues(
      appName: 'MioHere',
      packageName: 'org.ihere.ihere_app',
      version: '0.16.3',
      buildNumber: '34',
      buildSignature: '',
    );
    await tester.pumpWidget(
      MaterialApp(theme: islandTheme(), home: const DemoPage()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('island-tab-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('hiking'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Review demo message');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Accept messaging rules').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Accept messaging rules'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(MessageBubble, 'Review demo message'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(MessageBubble, 'Demo reply: message received 🙂'),
      findsOneWidget,
    );
    expect(find.textContaining('No radio transmission'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  test('new demo session does not retain previous edits', () async {
    final first = await DemoSession.create();
    await first.app.addTag('temporary');
    await first.app.setNodeAvatar(600);
    first.dispose();
    final next = await DemoSession.create();
    addTearDown(next.dispose);
    expect(next.app.tags, isNot(contains('temporary')));
    expect(next.app.avatarId, 0);
  });
}
