import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:miohere_app/protocol/institutions.dart';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'package:miohere_app/protocol/issuance.dart';
import 'package:miohere_app/ui/shell.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/ui/group_details.dart';
import 'package:miohere_app/ui/local_blacklist_page.dart';
import 'package:miohere_app/platform/message_notifications.dart';
import 'package:miohere_app/ui/theme.dart';
import 'package:miohere_app/l10n/ui_strings.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

class _MessageNotifications extends MessageNotifications {
  final shown = <({String conversation, String body, int unread})>[];
  @override
  Future<void> initialize({
    required void Function(String) onOpen,
    required bool finnish,
  }) async {}
  @override
  Future<void> show({
    required String conversation,
    required String body,
    required int unread,
  }) async {
    shown.add((conversation: conversation, body: body, unread: unread));
  }
}

void main() {
  testWidgets(
    'unsupported firmware cannot become writable through channel controls',
    (tester) async {
      final radio = _TestRadio()
        ..active = true
        ..privacySupported = false;
      final app = await _open(tester, radio, _MemoryStore());
      await app.addTag('hiking');
      await _tab(tester, 1);
      await _tap(tester, find.text('hiking'));
      expect(find.text('Update your radio firmware to send'), findsOneWidget);
      expect(find.text('Listen to channel'), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await expectLater(
        app.sendTag('hiking', 'Must not send'),
        throwsStateError,
      );
      expect(radio.lastPacket, isNull);
    },
  );
  testWidgets(
    'channel reacts to readiness and authorization changes without reopening',
    (tester) async {
      final radio = _TestRadio();
      final app = await _open(tester, radio, _MemoryStore());
      await app.addTag('hiking');
      await _tab(tester, 1);
      await _tap(tester, find.text('hiking'));
      expect(find.text('Connect your radio to send'), findsOneWidget);
      radio.active = true;
      radio.businessChanges.add(null);
      await tester.pumpAndSettle();
      expect(
        find.text('Start listening to this channel to send'),
        findsOneWidget,
      );
      await _tap(tester, find.text('Listen to channel'));
      final composer = find.byType(TextField);
      expect(tester.widget<TextField>(composer).enabled, isTrue);
      expect(
        app.discovering,
        isFalse,
        reason: 'Public interest broadcasting must not be required to send',
      );
      await tester.enterText(composer, 'Keep this draft');
      radio.readiness = false;
      radio.authorization = const DeviceIssuance(
        DeviceIssuanceState.expired,
        true,
        '0123456789ABCDEF',
        'MIOHERE-FI-2612-000001',
        1,
        1,
        1,
        '',
      );
      radio.businessChanges.add(null);
      await tester.pumpAndSettle();
      expect(
        find.text('Restore device authorization in Device'),
        findsOneWidget,
      );
      expect(tester.widget<TextField>(composer).enabled, isFalse);
      await expectLater(
        app.sendTag('hiking', 'Must not send'),
        throwsStateError,
      );
      expect(radio.lastPacket, isNull);
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Keep this draft',
      );
      radio.readiness = true;
      radio.businessChanges.add(null);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(composer).enabled, isTrue);
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Keep this draft',
      );
      await radio.disconnect();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(composer).enabled, isFalse);
      expect(find.text('Connect your radio to send'), findsOneWidget);
    },
  );

  testWidgets(
    'channel explains missing phone time and can resume after synchronization',
    (tester) async {
      final radio = _TestRadio()
        ..active = true
        ..readiness = false
        ..authorization = const DeviceIssuance(
          DeviceIssuanceState.phoneTimeRequired,
          false,
          '0123456789ABCDEF',
          'MIOHERE-FI-2612-000001',
          1,
          1,
          1,
          '',
        );
      final app = await _open(tester, radio, _MemoryStore());
      await app.addTag('hiking');
      await _tab(tester, 1);
      await _tap(tester, find.text('hiking'));
      expect(find.text('Synchronize phone time to send'), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      await _tap(tester, find.text('Synchronize phone time'));
      expect(radio.timeSyncCalls, 1);
      expect(find.text('Listen to channel'), findsOneWidget);
      await _tap(tester, find.text('Listen to channel'));
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      await radio.disconnect();
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'a background radio message reaches system notification delivery; muted messages do not',
    (tester) async {
      final radio = _TestRadio()..active = true;
      final notifications = _MessageNotifications();
      final app = await _open(
        tester,
        radio,
        _MemoryStore(),
        notifications: notifications,
      );
      app.joined.add('hiking');
      await app.setupRadio();
      await app.setGroupNotifications('hiking', joins: false);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      radio.receivedGroups.add(
        GroupData(
          slot: 1,
          payload: TagChat(
            '11' * 8,
            1,
            'peer',
            'radio notification test',
          ).encode(),
        ),
      );
      await tester.pumpAndSettle();
      expect(notifications.shown, hasLength(1));
      expect(notifications.shown.single.conversation, tagChannel('hiking'));
      expect(
        notifications.shown.single.body,
        contains('radio notification test'),
      );
      expect(notifications.shown.single.unread, 1);
      await app.setGroupNotifications('hiking', messages: false);
      radio.receivedGroups.add(
        GroupData(
          slot: 1,
          payload: TagChat('11' * 8, 2, 'peer', 'muted test').encode(),
        ),
      );
      await tester.pumpAndSettle();
      expect(notifications.shown, hasLength(1));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await app.leaveTag('hiking');
      await tester.pumpWidget(const SizedBox.shrink());
      await radio.receivedGroups.close();
    },
  );
  testWidgets('settings show the chosen avatar immediately and after reload', (
    tester,
  ) async {
    final store = _MemoryStore(), radio = _TestRadio();
    final app = await _open(tester, radio, store);
    await _tab(tester, 4);
    expect(find.byKey(const ValueKey('settings-avatar-0')), findsOneWidget);
    await app.setNodeAvatar(600);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-avatar-600')), findsOneWidget);
    final restored = MioHere(radio, store);
    await restored.load();
    expect(restored.avatarId, 600);
    restored.dispose();
  });
  testWidgets(
    'feeds load the configured directory automatically and expose no URL form',
    (tester) async {
      var calls = 0;
      final store = _MemoryStore();
      await _open(
        tester,
        _TestRadio(),
        store,
        directoryUrl: 'https://example.invalid/directory/catalog.json',
        directoryFetcher: (url) async {
          calls++;
          return '{"type":"miohere.subscription-directory","version":1,"packages":[],"categories":{}}';
        },
      );
      expect(calls, 0);
      await _tab(tester, 3);
      expect(calls, 1);
      expect(find.text('Open online directory'), findsNothing);
      expect(find.text('HTTPS directory URL'), findsNothing);
      final cached =
          jsonDecode((await store.getString('institution-directory-cache'))!)
              as Map;
      expect(cached['url'], 'https://example.invalid/directory/catalog.json');
      await _tab(tester, 4);
      await _tab(tester, 3);
      expect(calls, 1);
    },
  );
  testWidgets('startup attempts the last saved radio once without pairing', (
    tester,
  ) async {
    final radio = _TestRadio();
    final store = _MemoryStore();
    store.values['saved-radios'] =
        '{"older":"Old radio","test-radio":"Recent radio"}';
    store.values['last-radio-id'] = 'test-radio';
    final app = MioHere(radio, store);
    await app.load();
    await tester.pumpWidget(
      MaterialApp(
        home: Shell(app: app, radio: radio),
      ),
    );
    await tester.pumpAndSettle();
    expect(radio.startupConnections, ['test-radio']);
    expect(radio.pairAgainCalls, 0);
    await tester.pump();
    expect(radio.startupConnections, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
  });
  testWidgets(
    'one Tag entry opens its channel without broadcasting interests',
    (tester) async {
      final radio = _TestRadio()..active = true;
      final app = await _open(tester, radio, _MemoryStore());
      app.tags.add('hiking');
      await _tab(tester, 1);
      expect(find.text('Channels'), findsNothing);
      expect(find.byKey(const ValueKey('island-tab-5')), findsNothing);
      expect(find.text('hiking'), findsOneWidget);
      await _tap(tester, find.text('hiking'));
      expect(find.text('#hiking'), findsOneWidget);
      expect(find.byTooltip('Heard nodes'), findsOneWidget);
      expect(app.joined, contains('hiking'));
      expect(app.discovering, isFalse);
      expect(radio.lastPacket, isNot(isA<Interest>()));
      await app.leaveTag('hiking');
    },
  );
  testWidgets(
    'ignored history is hidden from channel previews and restored on undo',
    (tester) async {
      final app = await _open(
        tester,
        _TestRadio()..active = true,
        _MemoryStore(),
      );
      app.joined.add('hiking');
      app.chat[tagChannel('hiking')] = [
        (
          sender: '11' * 8,
          name: 'Node',
          text: 'Hidden old preview',
          outgoing: false,
          phoneTime: DateTime.now().millisecondsSinceEpoch,
        ),
      ];
      await app.ignoreNode(
        '11' * 8,
        IgnoreReason.abusiveLanguage,
        'Private reminder',
      );
      await _tab(tester, 1);
      expect(find.text('Hidden old preview'), findsNothing);
      await app.stopIgnoring('11' * 8);
      await tester.pumpAndSettle();
      expect(find.text('Hidden old preview'), findsOneWidget);
    },
  );
  for (final language in ['en', 'fi']) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('ignore dialog fits 320px in $language at scale $scale', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 850);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final app = MioHere(_TestRadio(), _MemoryStore());
        addTearDown(app.dispose);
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
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => editIgnoredNode(context, app, '11' * 8),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.enterText(find.byType(TextField), 'Private note 📻');
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'ignore editor saves a custom reason and blacklist allows review and undo',
    (tester) async {
      final app = MioHere(_TestRadio(), _MemoryStore());
      addTearDown(app.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => editIgnoredNode(context, app, '11' * 8),
                child: const Text('Ignore test node'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ignore test node'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<IgnoreReason>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other reason').last);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Ignore node'));
      expect(find.text('Write a reason or select a preset'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Personal reminder 📻');
      await _tap(tester, find.text('Ignore node'));
      expect(app.ignoredNodes['11' * 8]!.note, 'Personal reminder 📻');
      await tester.pumpWidget(MaterialApp(home: LocalBlacklistPage(app: app)));
      await tester.pumpAndSettle();
      expect(find.text('Personal reminder 📻'), findsOneWidget);
      expect(find.text('Other reason'), findsOneWidget);
      expect(find.textContaining('Ignored on:'), findsOneWidget);
      final created = app.ignoredNodes['11' * 8]!.createdAt;
      await _tap(tester, find.text('Edit reason'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Personal reminder 📻',
      );
      await tester.enterText(
        find.byType(TextField),
        'Updated private reminder',
      );
      await _tap(tester, find.text('Save reason'));
      expect(app.ignoredNodes['11' * 8]!.createdAt, created);
      expect(find.text('Updated private reminder'), findsOneWidget);

      await _tap(tester, find.text('Stop ignoring'));
      await _tap(tester, find.text('Stop ignoring').last);
      expect(app.ignoredNodes, isEmpty);
      expect(find.text('No ignored nodes'), findsOneWidget);
    },
  );
  for (final hardware in [
    'MioHere T9',
    'MioHere T9 Keyboard',
    'MioHere Card',
  ]) {
    testWidgets(
      'Correct illustration for $hardware hides after disconnecting',
      (tester) async {
        final t9 = hardware != 'MioHere Card';
        final radio = _TestRadio()
          ..active = true
          ..hardware = hardware;
        await _open(tester, radio, _MemoryStore());
        await tester.pumpAndSettle();
        final illustration = find.byKey(
          ValueKey(
            t9 ? 'connected-t9-illustration' : 'connected-card-illustration',
          ),
        );
        expect(illustration, findsOneWidget);
        final image = tester.widget<Image>(illustration);
        expect(
          (image.image as AssetImage).assetName,
          t9
              ? 'assets/branding/miohere-t9-cartoon-v1.png'
              : 'assets/branding/miohere-card-cartoon-v2.png',
        );
        await _tap(tester, illustration);
        expect(find.text('Device details'), findsOneWidget);
        Navigator.of(tester.element(find.text('Device details'))).pop();
        await tester.pumpAndSettle();
        await _tap(tester, find.text('Disconnect'));
        expect(illustration, findsNothing);
        expect(find.text('Your device'), findsOneWidget);
      },
    );
  }
  testWidgets('channel badge clears only on the visible resumed conversation', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final app = await _open(
      tester,
      _TestRadio()..active = true,
      _MemoryStore(),
    );
    app.joined.add('hiking');
    void incoming() {
      (app.chat[tagChannel('hiking')] ??= []).add((
        sender: '11' * 8,
        name: 'Node',
        text: 'Incoming',
        outgoing: false,
        phoneTime: 1,
      ));
      app.notifyInboxState();
    }

    incoming();
    await _tab(tester, 1);
    expect(app.unreadChats, 1);
    await _tap(tester, find.text('hiking'));
    expect(app.unreadChats, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    incoming();
    await tester.pump();
    expect(app.unreadChats, 1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(app.unreadChats, 0);
    await _tap(tester, find.byTooltip('Channel settings'));
    incoming();
    await tester.pumpAndSettle();
    expect(app.unreadChats, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(app.unreadChats, 0);
  });

  testWidgets('feed search and category filter a large channel list', (
    tester,
  ) async {
    final app = await _open(tester, _TestRadio(), _MemoryStore());
    final entries = Institution.readDirectory(
      jsonEncode({
        'version': 1,
        'institutions': [
          for (var i = 1; i <= 80; i++)
            {
              'id': 'campus-$i',
              'name': 'Campus Channel $i',
              'root_public_key': i.toRadixString(16).padLeft(2, '0') * 32,
              'publishers': [],
            },
        ],
      }),
    );
    for (final entry in entries) {
      app.trusted[entry.id] = entry;
    }
    await app.setFeedCategory('campus-79', 'Education');
    await _tab(tester, 3);
    await tester.enterText(
      find.byKey(const ValueKey('feed-search')),
      'Campus Channel 79',
    );
    await tester.pumpAndSettle();
    expect(find.text('Campus Channel 1'), findsNothing);
    final result = find.descendant(
      of: find.byType(ListTile),
      matching: find.text('Campus Channel 79'),
    );
    await tester.ensureVisible(result);
    expect(result, findsOneWidget);
    expect(app.matchesFeed(entries.last, query: 'Campus Channel 79'), isFalse);
  });

  testWidgets(
    'channel settings show only observed peer count and persist alert switches',
    (tester) async {
      final store = _MemoryStore(), radio = _TestRadio()..active = true;
      final app = MioHere(radio, store)..joined.add('hiking');
      addTearDown(app.dispose);
      await app.observeMember(
        'hiking',
        '11' * 8,
        'Alice',
        DateTime.now().millisecondsSinceEpoch,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: GroupDetailsPage(app: app, tag: 'hiking'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Node ${'11' * 8}'), findsNothing);
      expect(find.text('Recently heard: 1'), findsOneWidget);
      expect(find.text('Node activity'), findsNothing);
      expect(find.text('Alice'), findsNothing);
      await _tap(tester, find.text('New peers heard'));
      await _tap(tester, find.text('Messages'));
      expect(app.groupNotifications('hiking').joins, isFalse);
      expect(app.groupNotifications('hiking').messages, isFalse);
      final restored = MioHere(radio, store);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.groupNotifications('hiking').joins, isFalse);
      expect(
        restored.groupMembers('hiking').any((m) => m.id == '11' * 8),
        isTrue,
      );
    },
  );
  test('LoRa settings decode the Companion wire units and signed power', () {
    final frame = Uint8List(58);
    ByteData.sublistView(frame)
      ..setUint8(0, 5)
      ..setInt8(2, -3)
      ..setUint32(48, 869618, Endian.little)
      ..setUint32(52, 62500, Endian.little)
      ..setUint8(56, 8)
      ..setUint8(57, 5);
    expect(decodeLoRaSettings(frame), (
      frequencyKHz: 869618,
      bandwidthHz: 62500,
      spreadingFactor: 8,
      codingRate: 5,
      txPowerDbm: -3,
    ));
    expect(decodeLoRaSettings(frame.sublist(0, 57)), isNull);
  });

  testWidgets(
    'Offline shell keeps local tag, chat, bulletin and privacy pages available',
    (tester) async {
      final radio = Companion();
      await tester.pumpWidget(
        MaterialApp(
          home: Shell(app: MioHere(radio, _EmptyStore()), radio: radio),
        ),
      );
      expect(find.byTooltip('Radio offline'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Scan for radios'), 180);
      expect(find.text('Scan for radios'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('island-tab-1')));
      await tester.pumpAndSettle();
      expect(find.text('Your tags'), findsOneWidget);
      await _tap(tester, find.text('Interest discovery'));
      final discover = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Start discovery'),
      );
      expect(discover.onPressed, isNull);
      await tester.tap(find.byKey(const ValueKey('island-tab-3')));
      await tester.pumpAndSettle();
      expect(find.text('Subscriptions'), findsOneWidget);
    },
  );

  testWidgets('Device, tags and privacy controls save and restore', (
    tester,
  ) async {
    final store = _MemoryStore();
    final radio = _TestRadio();
    final app = await _open(tester, radio, store);

    await _tap(tester, find.text('Scan for radios'));
    expect(find.text('No radios found'), findsOneWidget);
    await app.rememberRadio('test-radio', 'Test T9');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('Test T9'));
    expect(find.byTooltip('Radio connected'), findsOneWidget);
    expect(find.text('Battery'), findsOneWidget);
    expect(find.text('91%'), findsOneWidget);
    expect(find.text('4.10 V · Estimated'), findsOneWidget);
    expect(find.byTooltip('Refresh battery'), findsOneWidget);
    expect(
      find.text('869.618 MHz · 62.5 kHz · SF8 · CR 4/5 · 20 dBm'),
      findsOneWidget,
    );
    expect(radio.location, isFalse);
    expect(find.text('Radio public key'), findsNothing);
    await _tap(tester, find.text('Test T9 6668…BD77'));
    expect(find.text('Device details'), findsOneWidget);
    expect(find.text('Radio public key'), findsOneWidget);
    expect(find.byTooltip('Copy public key'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await _tab(tester, 1);
    await _tap(tester, find.text('Add tag'));
    await tester.enterText(find.byType(TextFormField), 'invalid tag!');
    await _tap(tester, find.text('Add'));
    expect(
      find.text('Use 1–16 letters, digits or separated hyphens'),
      findsOneWidget,
    );
    expect(find.text('invalid tag!'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'hiking');
    await _tap(tester, find.text('Add'));
    expect(find.byType(AlertDialog), findsNothing);
    await _tap(tester, find.text('Interest discovery'));
    await _tap(tester, find.text('Start discovery'));
    expect(find.text('Stop discovery'), findsOneWidget);
    await _tap(tester, find.byTooltip('Manage hiking'));
    await _tap(tester, find.text('Channel settings'));
    await _tap(tester, find.text('Advertise hiking publicly'));
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.text('Start discovery'), findsOneWidget);
    expect(app.discovering, isFalse);
    expect(radio.lastPacket, isA<Interest>());
    expect((radio.lastPacket as Interest).tags, isEmpty);

    await _tab(tester, 4);
    expect(find.text('Your display name'), findsNothing);
    expect(find.text('Edit display name'), findsNothing);
    expect(find.text('Tag heatmap privacy'), findsOneWidget);
    expect(find.text('Set radio coordinates'), findsNothing);
    expect(app.contributeHeatmap, isFalse);
    expect(find.text('Share radio position'), findsNothing);
    expect(radio.location, isFalse);
    await _tap(tester, find.text('Bulletin alerts'));
    expect(app.alertOnBulletin, isTrue);
    expect(radio.location, isFalse);

    final restored = MioHere(radio, store);
    addTearDown(restored.dispose);
    await restored.load();
    expect(await store.getString('name'), isNull);
    expect(restored.tags, {'hiking'});
    expect(restored.selectedTags, isEmpty);
    expect(restored.shareLocation, isFalse);
    expect(restored.alertOnBulletin, isTrue);

    await _tab(tester, 0);
    await _tap(tester, find.text('Disconnect'));
    await _tap(tester, find.byTooltip('Radio actions'));
    await _tap(tester, find.text('Forget saved radio'));
    expect(find.text('Test T9'), findsNothing);
    expect(await store.getString('saved-radios'), '{}');
  });

  testWidgets(
    'Explicit Pair again renews the radio connection without deleting App data',
    (tester) async {
      final radio = _TestRadio();
      final store = _MemoryStore();
      final app = await _open(tester, radio, store);
      await app.rememberRadio('test-radio', 'Test T9');
      await app.addTag('hiking');
      await tester.pumpAndSettle();
      await _tap(tester, find.byTooltip('Radio actions'));
      await _tap(tester, find.text('Pair again'));
      expect(radio.pairAgainCalls, 0);
      await _tap(tester, find.text('Cancel'));
      expect(radio.pairAgainCalls, 0);
      await _tap(tester, find.byTooltip('Radio actions'));
      await _tap(tester, find.text('Pair again'));
      await _tap(tester, find.text('Pair'));
      expect(radio.pairAgainCalls, 1);
      expect(find.byTooltip('Radio connected'), findsOneWidget);
      expect(app.savedRadios['test-radio'], 'Test T9');
      expect(app.tags, contains('hiking'));
    },
  );

  testWidgets('Subscriptions require review and filter following independently', (
    tester,
  ) async {
    final store = _MemoryStore();
    final radio = _TestRadio();
    final app = await _open(tester, radio, store);
    await _tab(tester, 3);
    expect(find.text('Add subscriptions'), findsNothing);
    await _tap(tester, find.byTooltip('Add subscriptions'));
    await _tap(tester, find.text('Paste subscription material'));
    await tester.enterText(find.byType(TextFormField), '{bad json');
    await _tap(tester, find.text('Review'));
    expect(find.text('{bad json'), findsOneWidget);
    final generated = await tester.runAsync(
      () => Process.run('python', [
        '-c',
        r'''
from pathlib import Path
import importlib.util,json,time
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
p=Path('scripts/subscription_material.py')
s=importlib.util.spec_from_file_location('material',p);m=importlib.util.module_from_spec(s);s.loader.exec_module(m)
now=int(time.time())
root=Ed25519PrivateKey.from_private_bytes(bytes([5])*32)
publisher=Ed25519PrivateKey.from_private_bytes(bytes([6])*32)
print(json.dumps(m.create(root,publisher,'Trail Club','',now-60,now+3600,'TEST-ONLY')))
''',
      ]),
    );
    expect(generated!.exitCode, 0);
    final material = generated.stdout as String;
    final metadata = jsonDecode(material) as Map;
    final expectedId =
        'sha256:${hex(digestPrefix(fromHex((metadata['identity'] as Map)['public_key'] as String), 32))}';
    await tester.enterText(find.byType(TextFormField), material);
    await _tap(tester, find.text('Review'));
    expect(app.trusted, isEmpty);
    await _tap(tester, find.text('Introduction'));
    expect(find.text('About this channel'), findsOneWidget);
    expect(
      find.textContaining('has not provided an introduction'),
      findsOneWidget,
    );
    await _tap(tester, find.text('Review and subscribe'));
    expect(find.text('SHA-256 fingerprint'), findsOneWidget);
    await _tap(tester, find.text('Subscribe'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(app.trusted.keys, [expectedId]);
    expect(app.followed, {expectedId});
    final restored = MioHere(radio, store);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.trusted.keys, [expectedId]);
    expect(restored.followed, {expectedId});
    await _tap(tester, find.byTooltip('Unsubscribe'));
    expect(app.trusted.keys, [expectedId]);
    expect(app.followed, isEmpty);
    await _tap(tester, find.byTooltip('Manage subscription'));
    await _tap(tester, find.text('Remove trusted key'));
    expect(app.trusted, isEmpty);
  });

  testWidgets('Chat enforces byte limits and preserves failed drafts', (
    tester,
  ) async {
    final radio = _TestRadio()..active = true;
    final app = await _open(tester, radio, _MemoryStore());
    app.joined.add('hiking');
    await _tab(tester, 1);
    await _tap(tester, find.text('hiking'));
    final composer = find.byType(TextField);
    await tester.enterText(composer, 'ä' * 61);
    await tester.pumpAndSettle();
    expect(find.text('122 / 120 bytes'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.send))
          .onPressed,
      isNull,
    );

    await tester.enterText(composer, 'Meet at the trail');
    await tester.pumpAndSettle();
    radio.failNextSend = true;
    await _tap(tester, find.byTooltip('Send'));
    expect(
      find.text(
        'The radio could not send this message. Reconnect and try again. Your draft has been kept.',
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<TextField>(composer).controller!.text,
      'Meet at the trail',
    );
    expect(app.chat[tagChannel('hiking')], isNull);
    await _tap(tester, find.byTooltip('Retry send'));
    expect(find.text('Node 6668…BD77'), findsOneWidget);
    expect(find.byTooltip('Sent to radio'), findsOneWidget);
    expect(tester.widget<TextField>(composer).controller!.text, isEmpty);
    expect(app.chat[tagChannel('hiking')]!.single.outgoing, isTrue);
  });
}

class _EmptyStore implements LocalStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<MioHere> _open(
  WidgetTester tester,
  _TestRadio radio,
  LocalStore store, {
  String? directoryUrl,
  Future<String> Function(String)? directoryFetcher,
  MessageNotifications? notifications,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 1050);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final app = MioHere(radio, store);
  addTearDown(app.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Shell(
        app: app,
        radio: radio,
        directoryUrl: directoryUrl,
        directoryFetcher: directoryFetcher,
        notifications: notifications,
      ),
    ),
  );
  return app;
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      180,
      scrollable: find
          .descendant(
            of: find.byType(ListView).first,
            matching: find.byType(Scrollable),
          )
          .first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, int index) =>
    _tap(tester, find.byKey(ValueKey('island-tab-$index')));

class _TestRadio extends Companion {
  bool privacySupported = true;
  final businessChanges = StreamController<void>.broadcast(sync: true);
  @override
  Stream<void> get businessStateChanges => businessChanges.stream;
  bool? readiness;
  DeviceIssuance? authorization;
  @override
  DeviceIssuance? get issuance => authorization;
  int timeSyncCalls = 0;
  @override
  Future<void> synchronizePhoneTime() async {
    timeSyncCalls++;
  }

  @override
  Future<DeviceIssuance> refreshIssuance() async {
    authorization = const DeviceIssuance(
      DeviceIssuanceState.ready,
      true,
      '0123456789ABCDEF',
      'MIOHERE-FI-2612-000001',
      1,
      1,
      1,
      '',
    );
    readiness = true;
    businessChanges.add(null);
    return authorization!;
  }

  final receivedGroups = StreamController<GroupData>.broadcast(sync: true);
  @override
  Stream<GroupData> get groups => receivedGroups.stream;
  final _connections = StreamController<bool>.broadcast(sync: true);
  @override
  Stream<bool> get connected => _connections.stream;
  @override
  bool get supportsPrivateTags => privacySupported;
  @override
  bool get businessReady => active && privacySupported && (readiness ?? true);
  bool active = false;
  int pairAgainCalls = 0;
  bool failNextSend = false;
  bool? location;
  TagPacket? lastPacket;
  ({double latitude, double longitude})? _coordinates;

  @override
  Uint8List? get publicKey => active ? Uint8List(32) : null;
  @override
  String? get connectedId => active ? 'test-radio' : null;
  @override
  String get name => 'Test T9';
  @override
  LoRaSettings? get loRaSettings => active
      ? (
          frequencyKHz: 869618,
          bandwidthHz: 62500,
          spreadingFactor: 8,
          codingRate: 5,
          txPowerDbm: 20,
        )
      : null;
  @override
  Future<void> scan() async {}
  @override
  Future<void> reconnect(String id) async => active = true;
  final startupConnections = <String>[];
  @override
  Future<void> reconnectSaved(String id) async {
    startupConnections.add(id);
    active = true;
  }

  @override
  Future<void> pairAgain(String id) async {
    pairAgainCalls++;
    active = true;
  }

  @override
  Future<void> disconnect() async {
    active = false;
    _connections.add(false);
  }

  @override
  void listenForMessages() {}
  @override
  Future<void> readBattery() async => batteryMillivolts = 4100;
  @override
  Future<void> setAdvertLocation(bool enabled) async => location = enabled;
  @override
  Future<List<Peer>> contacts() async => [];
  @override
  Future<int> channel(String name, Uint8List key) async => 1;
  @override
  Future<void> releaseChannel(String name, Uint8List key) async {}
  @override
  Future<void> sendGroup(int slot, Uint8List payload) async {
    if (failNextSend) {
      failNextSend = false;
      throw StateError('Radio rejected the message');
    }
    lastPacket = TagPacket.decode(payload);
  }

  @override
  ({double latitude, double longitude})? get coordinates => _coordinates;
  @override
  Future<void> setCoordinates(double latitude, double longitude) async {
    _coordinates = (latitude: latitude, longitude: longitude);
  }
}

class _MemoryStore implements LocalStore {
  final values = <String, Object>{'messaging-rules-v1': 'accepted'};
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<int?> getInt(String key) async => values[key] as int?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] as List<String>?;
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  Future<void> setInt(String key, int value) async => values[key] = value;
  @override
  Future<void> setStringList(String key, List<String> value) async =>
      values[key] = List.of(value);
}
