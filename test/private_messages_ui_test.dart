import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'package:miohere_app/domain/node_avatar.dart';
import 'package:miohere_app/ui/private_messages.dart';
import 'package:miohere_app/ui/theme.dart';
import 'support/direct_fakes.dart';

void main() {
  late DirectTestRadio radio;
  late MioHere app;
  Future<void> prepare(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    radio = DirectTestRadio();
    app = MioHere(radio, DirectTestStore());
    await app.store.setString('messaging-rules-v1', 'accepted');
    app.joined.add('hiking');
    await app.setupRadio();
    await app.rememberNode(radio.peer, 'hiking', key: hex(radio.peerKey));
  }

  void widgetCase(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await prepare(tester);
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        app.dispose();
        await radio.close();
      }
    });
  }

  Widget root(Widget home, {String language = 'en', double scale = 1}) =>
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
        home: home,
      );

  widgetCase(
    'private messages render the received peer avatar and refresh it',
    (tester) async {
      final conversation = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      await app.setNodeAvatar(7);
      await app.receiveNodeIdentity(
        NodeIdentity(radio.peer, 1, radio.peerKey, ['hiking'], avatarId: 600),
      );
      radio.directController.add((
        prefix: hex(radio.peerKey).substring(0, 12),
        timestamp: 42,
        text: 'remote avatar test',
      ));
      await tester.pumpWidget(
        root(PrivateConversationPage(app: app, conversation: conversation)),
      );
      await tester.pumpAndSettle();
      expect(find.text(nodeAvatars[600]), findsWidgets);
      expect(find.text(nodeAvatars[7]), findsNothing);
      await app.receiveNodeIdentity(
        NodeIdentity(radio.peer, 2, radio.peerKey, ['hiking'], avatarId: 601),
      );
      await tester.pumpAndSettle();
      expect(find.text(nodeAvatars[600]), findsNothing);
      expect(find.text(nodeAvatars[601]), findsWidgets);
    },
  );

  widgetCase(
    'heard-node avatar opens details and a working source-tag private conversation',
    (tester) async {
      await tester.pumpWidget(root(ChannelNodesPage(app: app, tag: 'hiking')));
      await tester.tap(find.byType(NodeAvatar));
      await tester.pumpAndSettle();
      expect(find.text('Node details'), findsOneWidget);
      await tester.tap(find.text('Start private chat'));
      await tester.pumpAndSettle();
      expect(find.byType(PrivateConversationPage), findsOneWidget);
      expect(find.text('From #hiking'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Hello 👋');
      await tester.pump();
      await tester.tap(find.byTooltip('Send private message'));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for delivery confirmation'), findsOneWidget);
      expect(find.text('Received by the other radio'), findsNothing);
      await app.receiveDirectAck((
        ack: app.privateConversations.single.messages.single.ack!,
        roundTripMs: 10,
      ));
      await tester.pumpAndSettle();
      expect(find.text('Received by the other radio'), findsOneWidget);
      await tester.tap(find.byTooltip('About delivery'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('It does not mean the person has read it.'),
        findsOneWidget,
      );
    },
  );
  widgetCase('memo editor saves local labels without sending radio messages', (
    tester,
  ) async {
    await tester.pumpWidget(
      root(NodeDetailsPage(app: app, node: radio.peer, sourceTag: 'hiking')),
    );
    await tester.tap(find.text('Edit memo tags'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Antenna test\nWeekend');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(app.nodeProfiles[radio.peer]!.memoTags, ['Antenna test', 'Weekend']);
    expect(find.text('Antenna test'), findsOneWidget);
    expect(radio.sentDirect, isEmpty);
    expect(radio.sentGroups, isEmpty);
  });
  widgetCase(
    'opening the conversation clears unread; inspecting a node does not',
    (tester) async {
      await app.receiveDirectText((
        prefix: hex(radio.peerKey.take(6).toList()),
        timestamp: 1,
        text: 'new message',
      ));
      expect(app.unreadPrivate, 1);
      await tester.pumpWidget(
        root(NodeDetailsPage(app: app, node: radio.peer, sourceTag: 'hiking')),
      );
      await tester.pumpAndSettle();
      expect(app.unreadPrivate, 1);
      await tester.pumpWidget(
        root(
          PrivateConversationPage(
            app: app,
            conversation: app.privateConversations.single,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(app.unreadPrivate, 0);
    },
  );
  for (final language in ['en', 'fi']) {
    for (final scale in [1.0, 1.5, 2.0]) {
      widgetCase(
        'private delivery and retry fit 320px in $language at $scale',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(320, 700);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final c = await app.openPrivateConversation(
            radio.peer,
            sourceTag: 'hiking',
          );
          radio.reject = true;
          await app.sendPrivate(c, 'A private message 👋');
          await tester.pumpWidget(
            root(
              PrivateConversationPage(app: app, conversation: c),
              language: language,
              scale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.text(language == 'fi' ? 'Ei lähetetty' : 'Not sent'),
            findsOneWidget,
          );
          final retry = find.text(
            language == 'fi' ? 'Yritä uudelleen' : 'Retry',
          );
          await tester.ensureVisible(retry);
          radio.reject = false;
          await tester.tap(retry);
          await tester.pumpAndSettle();
          expect(
            find.text(
              language == 'fi'
                  ? 'Odotetaan toimitusvahvistusta'
                  : 'Waiting for delivery confirmation',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
