import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/institutions.dart';
import 'package:miohere_app/protocol/wire.dart';

class _KeyboardRadio extends _Radio implements LocalTagRadio {
  _KeyboardRadio() : super(7, 0);
  @override
  bool get managesLocalTags => true;
}

void main() {
  test(
    'an earlier phone exit must not delete a later keyboard rejoin',
    () async {
      for (final radio in [_KeyboardRadio(), _Radio(1, 0)]) {
        radio.other = _Radio(2, 0);
        final store = _Store();
        final app = MioHere(radio, store);
        addTearDown(app.dispose);
        final name = tagChannel('hiking');
        await app.addTag('hiking');
        await app.allowTag('hiking');
        expect(radio.slots.containsKey(name), isTrue);
        await app.leaveTag('hiking');
        expect(radio.slots.containsKey(name), isFalse);
        // The radio has independently acquired the same channel since exit.
        radio.slots[name] = 17;
        final restored = MioHere(radio, store);
        addTearDown(restored.dispose);
        await restored.load();
        await restored.setupRadio();
        expect(restored.joined, isEmpty);
        expect(restored.exited, contains('hiking'));
        if (radio is _KeyboardRadio) {
          expect(radio.slots[name], 17);
          await restored.allowTag('hiking');
          expect(restored.joined, contains('hiking'));
          await restored.leaveTag('hiking');
          expect(radio.slots.containsKey(name), isFalse);
        } else {
          expect(radio.slots.containsKey(name), isFalse);
        }
      }
    },
  );
  test(
    'hiding advanced controls preserves saved business timing without radio writes',
    () async {
      final radio = _Radio(1, 0),
          store = _Store(),
          app = MioHere(_Radio(2, 20), _Store());
      addTearDown(app.dispose);
      final settings = MioHere(radio, store);
      addTearDown(settings.dispose);
      await expectLater(
        settings.setAnnouncementSeconds(1),
        throwsFormatException,
      );
      await settings.setAdvancedMode(true);
      await settings.setAnnouncementSeconds(300);
      await settings.setRecentObservationSeconds(600);
      for (var i = 0; i < 100; i++) {
        expect(
          settings.nextAnnouncementDelay().inSeconds,
          inInclusiveRange(240, 360),
        );
      }
      final loaded = MioHere(radio, store);
      addTearDown(loaded.dispose);
      await loaded.load();
      expect(loaded.advancedMode, isTrue);
      expect(loaded.announcementSeconds, 300);
      expect(loaded.recentObservationSeconds, 600);
      await expectLater(
        loaded.setAnnouncementSeconds(0),
        throwsFormatException,
      );
      await expectLater(
        loaded.setRecentObservationSeconds(1),
        throwsFormatException,
      );
      await loaded.setAdvancedMode(false);
      expect(loaded.announcementSeconds, 300);
      expect(loaded.recentObservationSeconds, 600);
      final hidden = MioHere(radio, store);
      addTearDown(hidden.dispose);
      await hidden.load();
      expect(hidden.advancedMode, isFalse);
      expect(hidden.announcementSeconds, 300);
      expect(hidden.recentObservationSeconds, 600);
      expect(radio.slots, isEmpty);
    },
  );
  test(
    'a Tag channel receives without advertising or observing a peer first',
    () async {
      final sender = _Radio(1, 0), radio = _Radio(2, 20);
      sender.other = radio;
      radio.other = sender;
      final app = MioHere(radio, _Store());
      addTearDown(app.dispose);
      await app.addTag('hiking');
      await app.allowTag('hiking');
      expect(app.discovering, isFalse);
      expect(app.joined, {'hiking'});
      final slot = radio.slots[tagChannel('hiking')]!;
      radio._incoming.add(
        GroupData(
          slot: slot,
          payload: TagChat(
            hex(digestPrefix(sender.publicKey, 8)),
            1,
            'Node',
            'Hello',
          ).encode(),
          packetId: 'cd' * 16,
          sentAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      );
      await _flush();
      expect(app.visibleChat(tagChannel('hiking')).single.text, 'Hello');
      expect(app.recent('hiking'), 0);
    },
  );
  test(
    'private packet replay is rejected after App reload and new counter session is accepted',
    () async {
      final first = _Radio(1, 0), second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final store = _Store(), app = MioHere(second, _Store());
      addTearDown(app.dispose);
      final receiver = MioHere(second, store);
      addTearDown(receiver.dispose);
      await receiver.load();
      await receiver.addTag('hiking');
      await receiver.toggleDiscovery();
      await _flush();
      final slot = second.slots[tagChannel('hiking')]!;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final id = hex(digestPrefix(first.publicKey, 8));
      final message = GroupData(
        slot: slot,
        payload: TagChat(id, 9, 'Node', 'Private first').encode(),
        packetId: 'ab' * 16,
        sentAt: now,
      );
      second._incoming.add(message);
      await _flush();
      expect(receiver.chat[tagChannel('hiking')]!.length, 1);
      final restored = MioHere(second, store);
      addTearDown(restored.dispose);
      await restored.load();
      await restored.setupRadio();
      second._incoming.add(message);
      await _flush();
      expect(restored.chat[tagChannel('hiking')]!.length, 1);
      second._incoming.add(
        GroupData(
          slot: slot,
          payload: TagChat(id, 10, 'Node', 'Stale').encode(),
          packetId: 'cd' * 16,
          sentAt: now - 121,
        ),
      );
      await _flush();
      expect(restored.chat[tagChannel('hiking')]!.length, 1);
      second._incoming.add(
        GroupData(
          slot: slot,
          payload: TagChat(id, 1, 'Node', 'New session').encode(),
          packetId: 'ef' * 16,
          sentAt: now + 1,
        ),
      );
      await _flush();
      expect(restored.chat[tagChannel('hiking')]!.length, 2);
    },
  );
  test(
    'failed blacklist persistence does not claim success or poison later saves',
    () async {
      final store = _FailingIgnoreStore();
      final app = MioHere(_Radio(1, 0), store);
      addTearDown(app.dispose);
      await expectLater(
        app.ignoreNode('11' * 8, IgnoreReason.spam, 'note'),
        throwsStateError,
      );
      expect(app.ignoredNodes, isEmpty);
      store.fail = false;
      await app.ignoreNode('11' * 8, IgnoreReason.spam, 'saved after retry');
      expect(app.ignoredNodes['11' * 8]!.note, 'saved after retry');
    },
  );
  test(
    'local ignore records survive reload with reasons and preserve legacy scope',
    () async {
      final store = _Store(), app = MioHere(_Radio(1, 0), _Store());
      addTearDown(app.dispose);
      final saved = MioHere(_Radio(2, 20), store);
      addTearDown(saved.dispose);
      await saved.setMuted('${tagChannel('hiking')}:${'22' * 8}', true);
      await saved.ignoreNode(
        '11' * 8,
        IgnoreReason.harassment,
        'Repeated insults 📻',
      );
      final created = saved.ignoredNodes['11' * 8]!.createdAt;
      await saved.ignoreNode('11' * 8, IgnoreReason.spam, 'Changed my note');
      final restored = MioHere(_Radio(2, 20), store);
      addTearDown(restored.dispose);
      await restored.load();
      final record = restored.ignoredNodes['11' * 8]!;
      expect(record.reason, IgnoreReason.spam);
      expect(record.note, 'Changed my note');
      expect(record.createdAt, created);
      expect(restored.isIgnored(tagChannel('cycling'), '11' * 8), isTrue);
      expect(restored.isIgnored(tagChannel('cycling'), '22' * 8), isFalse);
      expect(restored.isIgnored(tagChannel('hiking'), '22' * 8), isTrue);
      expect(
        () => restored.ignoreNode('33' * 8, IgnoreReason.other, '  '),
        throwsFormatException,
      );
      await restored.stopIgnoring('11' * 8);
      final again = MioHere(_Radio(2, 20), store);
      addTearDown(again.dispose);
      await again.load();
      expect(again.ignoredNodes, isEmpty);
    },
  );
  test(
    'ignored nodes drop future channel messages and alerts across Tags',
    () async {
      final first = _Radio(1, 0), second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final a = MioHere(first, _Store()), b = MioHere(second, _Store());
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await a.load();
      await b.load();
      for (final tag in ['hiking', 'cycling']) {
        await a.addTag(tag);
        await b.addTag(tag);
      }
      await a.toggleDiscovery();
      await b.toggleDiscovery();
      await _flush();
      await a.sendTag('hiking', 'Before ignore');
      await _flush();
      expect(b.chat[tagChannel('hiking')]!.length, 1);
      final sender = hex(digestPrefix(first.publicKey, 8));
      await b.ignoreNode(
        sender,
        IgnoreReason.abusiveLanguage,
        'My private reason',
      );
      expect(b.unreadCount(tagChannel('hiking')), 0);
      final alerts = <String>[];
      final sub = b.alerts.listen(alerts.add);
      addTearDown(sub.cancel);
      await a.sendTag('hiking', 'Ignored hiking');
      await a.sendTag('cycling', 'Ignored cycling');
      await _flush();
      expect(b.chat[tagChannel('hiking')]!.length, 1);
      expect(b.chat[tagChannel('cycling')], isNull);
      expect(b.unreadChats, 0);
      expect(alerts, isEmpty);
      expect(b.heardPeerCount('hiking'), 0);
      await b.stopIgnoring(sender);
      await a.sendTag('cycling', 'Allowed again');
      await _flush();
      expect(b.chat[tagChannel('cycling')]!.single.text, 'Allowed again');
      expect(alerts.where((s) => s.contains('Allowed again')), hasLength(1));
    },
  );
  test(
    'channel observations have no 256-peer quota and expire by time',
    () async {
      final app = MioHere(_Radio(1, 0), _Store())..joined.add('hiking');
      addTearDown(app.dispose);
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < 320; i++) {
        await app.observeMember(
          'hiking',
          i.toRadixString(16).padLeft(16, '0'),
          '',
          now,
        );
      }
      expect(app.heardPeerCount('hiking'), 320);
      await app.observeMember('hiking', '0000000000000001', '', now);
      expect(app.heardPeerCount('hiking'), 320);
      await app.observeMember('hiking', 'ffffffffffffffff', '', now + 120001);
      expect(app.groupMembers('hiking').where((p) => !p.self).length, 1);
    },
  );
  test(
    'Tag channel text preserves emoji and applies the UTF-8 byte budget',
    () {
      final text = '你好 🌲📻 👨‍👩‍👧‍👦';
      final packet = TagChat('11' * 8, 1, 'Node 1111111111111111', text);
      expect((TagPacket.decode(packet.encode()) as TagChat).text, text);
      expect(TagChat('11' * 8, 2, 'Node', '📻' * 30).encode(), isNotEmpty);
      expect(
        () => TagChat('11' * 8, 3, 'Node', '📻' * 31).encode(),
        throwsFormatException,
      );
    },
  );
  test(
    'directory metadata refresh preserves subscriptions and refuses a root change',
    () async {
      final app = MioHere(_Radio(1, 0), _Store());
      addTearDown(app.dispose);
      final (original, _) = await _signedBulletin();
      await app.pin(original);
      await app.follow(original.id, true);
      final updated = Institution.readDirectory(
        jsonEncode({
          'version': 1,
          'institutions': [
            {
              ...original.json,
              'description': 'Updated signed-channel information',
            },
          ],
        }),
      ).single;
      await app.refreshKnownInstitutions([updated]);
      expect(
        app.trusted[original.id]!.description,
        'Updated signed-channel information',
      );
      expect(app.followed, contains(original.id));
      final foreign = Institution.readDirectory(
        jsonEncode({
          'version': 1,
          'institutions': [
            {
              ...original.json,
              'root_public_key': 'ff' * 32,
              'publishers': [],
              'description': 'Wrong key',
            },
          ],
        }),
      ).single;
      await app.refreshKnownInstitutions([foreign]);
      expect(app.trusted[original.id]!.root, original.root);
      expect(
        app.trusted[original.id]!.description,
        'Updated signed-channel information',
      );
    },
  );

  test(
    'heatmap is opt-in, broadcasts coarse areas and withdraws on disabling',
    () async {
      final first = _Radio(1, 0), second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final a = MioHere(first, _Store()), b = MioHere(second, _Store());
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await a.load();
      await b.load();
      await a.addTag('hiking');
      await b.addTag('hiking');
      await a.toggleDiscovery();
      await b.toggleDiscovery();
      await a.updateHeatmapArea(60.17, 24.94);
      await _flush();
      expect(b.heatmap.areas('hiking', DateTime.now()), isEmpty);
      await a.setHeatmapContribution(true);
      await _flush();
      expect(b.heatmap.areas('hiking', DateTime.now()).single.cell.sizeKm, 1);
      expect(b.heatmap.areas('hiking', DateTime.now()).single.count, 1);
      await a.setHeatmapContribution(false);
      await _flush();
      expect(b.heatmap.areas('hiking', DateTime.now()), isEmpty);
      expect(a.heatmapHasFreshArea, isFalse);
      await expectLater(a.setHeatmapScale(-1), throwsFormatException);
    },
  );

  test(
    'drafts survive restart and successful clearing removes the saved value',
    () async {
      final radio = _Radio(1, 0), store = _Store();
      final app = MioHere(radio, store);
      addTearDown(app.dispose);
      await app.load();
      await app.saveDraft(tagChannel('hiking'), 'Unsent draft');
      final restored = MioHere(radio, store);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.drafts[tagChannel('hiking')], 'Unsent draft');
      await restored.saveDraft(tagChannel('hiking'), '');
      final again = MioHere(radio, store);
      addTearDown(again.dispose);
      await again.load();
      expect(again.drafts.containsKey(tagChannel('hiking')), isFalse);
    },
  );

  test(
    'unread group counts survive reload, ignore outgoing and respect node mute',
    () async {
      final first = _Radio(1, 0), second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final a = MioHere(first, _Store()), store = _Store();
      final b = MioHere(second, store);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await a.load();
      await b.load();
      await a.addTag('hiking');
      await b.addTag('hiking');
      await a.toggleDiscovery();
      await b.toggleDiscovery();
      await _flush();
      await a.sendTag('hiking', 'First incoming');
      await _flush();
      expect(b.unreadCount(tagChannel('hiking')), 1);
      expect(b.unreadChats, 1);
      await b.sendTag('hiking', 'My outgoing');
      await _flush();
      expect(b.unreadChats, 1);
      final restored = MioHere(second, store);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.unreadChats, 1);
      await b.markConversationRead(tagChannel('hiking'));
      expect(b.unreadChats, 0);
      await a.sendTag('hiking', 'Second incoming');
      await _flush();
      expect(b.unreadChats, 1);
      final sender = hex(digestPrefix(first.publicKey, 8));
      await b.setMuted('${tagChannel('hiking')}:$sender', true);
      expect(b.unreadChats, 0);
    },
  );

  test(
    'feed search, categories and unread state stay independent of notification settings',
    () async {
      final radio = _Radio(1, 0), store = _Store();
      final app = MioHere(radio, store);
      addTearDown(app.dispose);
      await app.load();
      final (institution, bytes) = await _signedBulletin();
      await app.pin(institution);
      await app.follow(institution.id, true);
      final item = (
        institution: institution.id,
        root: institution.root,
        message: Announcement.decode(bytes)!,
        phoneTime: DateTime.now().millisecondsSinceEpoch,
      );
      app.bulletins.add(item);
      await app.setFeedCategory(institution.id, 'Outdoors');
      expect(
        app.matchesFeed(institution, query: 'TRAIL open', category: 'Outdoors'),
        isTrue,
      );
      expect(app.matchesFeed(institution, category: 'Education'), isFalse);
      expect(app.matchesBulletin(item, query: 'trail'), isTrue);
      expect(app.unreadBulletins, 1);
      await app.toggleBulletinAlerts(false);
      expect(app.unreadBulletins, 1);
      await app.markBulletinRead(item);
      expect(app.unreadBulletins, 0);
      expect(app.matchesFeed(institution, scope: FeedScope.unread), isFalse);
      await app.importFeedCategories(
        jsonEncode({
          'categories': {institution.id: 'Education', 'unknown': 'Ignored'},
        }),
        [institution],
      );
      expect(
        app.feedCategory(institution.id),
        'Outdoors',
        reason: 'Directory metadata must preserve the local category',
      );
      expect(app.feedCategories.containsKey('unknown'), isFalse);
      final restored = MioHere(radio, store);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.feedCategory(institution.id), 'Outdoors');
      expect(restored.bulletinUnread(item), isFalse);
    },
  );

  test(
    'an advertised tag creates a usable self-only group without a matching peer',
    () async {
      final radio = _Radio(1, 0)..other = _Radio(2, 20);
      final app = MioHere(radio, _Store());
      addTearDown(app.dispose);
      await app.addTag('hiking');
      await app.toggleDiscovery();
      expect(app.joined, {'hiking'});
      expect(app.recent('hiking'), 0);
      expect(app.groupMembers('hiking').single.self, isTrue);
      expect(radio.slots.keys, [discoveryChannel, tagChannel('hiking')]);
    },
  );
  test(
    'group broadcasts maintain members and independent notification preferences',
    () async {
      final first = _Radio(1, 0), second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final store = _Store();
      final a = MioHere(first, _Store()), b = MioHere(second, store);
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      final firstId = hex(digestPrefix(first.publicKey, 8));
      final secondId = hex(digestPrefix(second.publicKey, 8));
      await a.addTag('hiking');
      await b.addTag('hiking');
      await b.setGroupNotifications(
        'hiking',
        joins: false,
        messages: false,
        departures: true,
      );
      final alerts = <String>[];
      final subscription = b.alerts.listen(alerts.add);
      addTearDown(subscription.cancel);
      await a.toggleDiscovery();
      await b.toggleDiscovery();
      await a.addTag('coffee');
      await _flush();
      expect(b.joined, contains('hiking'));
      expect(
        b.groupMembers('hiking').any((m) => m.id == firstId && m.recent),
        isTrue,
      );
      expect(
        b.groupMembers('hiking').any((m) => m.id == secondId && m.self),
        isTrue,
      );
      expect(alerts, isEmpty);
      final legacyId = 'ef' * 8;
      await first.sendGroup(
        first.slots[discoveryChannel]!,
        Interest(legacyId, 9000, ['hiking'], name: 'Legacy nickname').encode(),
      );
      await first.sendGroup(
        first.slots[tagChannel('hiking')]!,
        TagChat(
          legacyId,
          9001,
          'Legacy nickname',
          'Legacy channel payload',
        ).encode(),
      );
      await _flush();
      expect(
        b.groupMembers('hiking').firstWhere((m) => m.id == legacyId).name,
        'Node $legacyId',
      );
      expect(b.chat[tagChannel('hiking')]!.last.name, 'Node $legacyId');
      expect(
        b
            .groupActivity('hiking')
            .any((event) => event['name'] == 'Legacy nickname'),
        isFalse,
      );
      final start = DateTime.now().millisecondsSinceEpoch;
      await a.sendTag('hiking', 'Quiet group message');
      await _flush();
      expect(alerts, isEmpty);
      expect(
        b.chat[tagChannel('hiking')]!.last.phoneTime,
        greaterThanOrEqualTo(start),
      );
      await b.setGroupNotifications('hiking', messages: true, joins: true);
      await a.sendTag('hiking', 'Visible group alert');
      await _flush();
      expect(
        alerts.any((s) => s.contains('Node $firstId: Visible group alert')),
        isTrue,
      );
      expect(b.chat[tagChannel('hiking')]!.last.name, 'Node $firstId');
      final joins = b
          .groupActivity('hiking')
          .where((e) => e['kind'] == 'joined')
          .length;
      await a.addTag('walking');
      await _flush();
      expect(
        b.groupActivity('hiking').where((e) => e['kind'] == 'joined').length,
        joins,
      );
      await a.toggleDiscovery();
      await _flush();
      expect(
        b.groupMembers('hiking').firstWhere((m) => m.id == firstId).recent,
        isFalse,
      );
      expect(alerts.any((s) => s.contains('withdrew')), isTrue);
      final restored = MioHere(second, store);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.groupNotifications('hiking').departures, isTrue);
      expect(
        restored.groupMembers('hiking').any((m) => m.id == firstId),
        isTrue,
      );
      expect(
        restored
            .groupMembers('hiking')
            .where((m) => !m.self)
            .every((m) => !m.recent),
        isTrue,
      );
    },
  );

  test('named interest presence is versioned and rejects malformed names', () {
    final packet = Interest('01' * 8, 1, ['hiking'], name: 'Alice');
    final decoded = TagPacket.decode(packet.encode()) as Interest;
    expect(decoded.name, 'Alice');
    expect(decoded.tags, ['hiking']);
    expect(
      TagPacket.decode(Interest('01' * 8, 2, ['hiking']).encode()),
      isA<Interest>(),
    );
    final corrupt = packet.encode()..[16] = 255;
    expect(TagPacket.decode(corrupt), isNull);
  });
  test('two radios match, exchange chat and persist a local exit', () async {
    final first = _Radio(1, 0);
    final second = _Radio(2, 20);
    first.other = second;
    second.other = first;
    final firstStore = _Store();
    final secondStore = _Store();
    final a = MioHere(first, firstStore);
    final b = MioHere(second, secondStore);
    final channel = tagChannel('hiking');
    addTearDown(a.dispose);
    addTearDown(b.dispose);

    await a.addTag('Hiking');
    await b.addTag('hiking');
    await a.toggleDiscovery();
    await b.toggleDiscovery();
    await _flush();
    // The first beacon preceded the second radio's discovery configuration.
    await a.addTag('coffee');
    await _flush();
    expect(a.joined, {'hiking', 'coffee'});
    expect(b.joined, {'hiking'});
    expect(a.recent('hiking'), 1);
    expect(b.recent('hiking'), 1);

    await a.sendTag('hiking', 'Meet at the trailhead');
    await _flush();
    final incoming = b.chat[channel]!.single;
    expect(incoming.text, 'Meet at the trailhead');
    expect(incoming.outgoing, false);
    await b.setMuted('$channel:${incoming.sender}', true);
    await b.leaveTag('hiking');
    expect(second.slots.containsKey(channel), false);
    await a.addTag('running');
    await _flush();
    expect(b.joined.isEmpty, true);

    final restored = MioHere(second, secondStore);
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.exited, {'hiking'});
    expect(restored.joined.isEmpty, true);
    expect(restored.muted, {'$channel:${incoming.sender}'});
    expect(restored.chat[channel]!.single.text, incoming.text);
  });

  test('unmatched tags stay out and an exhausted channel retries', () async {
    final first = _Radio(1, 0);
    final second = _Radio(2, 20)..channelLimit = 1;
    first.other = second;
    second.other = first;
    final a = MioHere(first, _Store());
    final b = MioHere(second, _Store());
    addTearDown(a.dispose);
    addTearDown(b.dispose);

    await b.addTag('hiking');
    await b.toggleDiscovery();
    await a.addTag('coffee');
    await a.toggleDiscovery();
    await _flush();
    expect(b.joined, isEmpty);
    expect(second.slots.keys, [discoveryChannel]);

    await a.addTag('hiking');
    await _flush();
    expect(b.joined, isEmpty);
    expect(b.notice, contains('Leave a channel'));
    expect(second.slots.keys, [discoveryChannel]);

    second.channelLimit = 2;
    await a.addTag('camping');
    await _flush();
    expect(b.joined, {'hiking'});
    expect(second.slots.keys, [discoveryChannel, tagChannel('hiking')]);
    await b.addTag('walking');
    await _flush();

    await second.disconnect();
    await _flush();
    second.slots.clear();
    await b.setupRadio();
    expect(second.slots.keys, [discoveryChannel, tagChannel('hiking')]);
    expect(b.discovering, isFalse);
    await a.sendTag('hiking', 'Reconnected');
    await _flush();
    expect(b.chat[tagChannel('hiking')]!.single.text, 'Reconnected');
  });

  test(
    'native MeshCore direct traffic is ignored by the interest App',
    () async {
      final first = _Radio(1, 0);
      final second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final a = MioHere(first, _Store());
      final b = MioHere(second, _Store());
      addTearDown(a.dispose);
      addTearDown(b.dispose);

      await first.sendDirect(
        hex(second.publicKey),
        'Ordinary MeshCore private traffic',
      );
      await _flush();

      expect(a.chat, isEmpty);
      expect(b.joined, isEmpty);
      expect(b.chat, isEmpty);
    },
  );

  test(
    'signed institutional broadcast reaches the subscribed feed offline',
    () async {
      final first = _Radio(1, 0);
      final second = _Radio(2, 20);
      first.other = second;
      second.other = first;
      final a = MioHere(first, _Store());
      final receiverStore = _Store();
      final b = MioHere(second, receiverStore);
      addTearDown(a.dispose);
      addTearDown(b.dispose);

      final (institution, payload) = await _signedBulletin();
      await a.pin(institution);
      await b.pin(institution);
      await a.publish(hex(payload));
      await _flush();
      expect(
        b.bulletins,
        isEmpty,
        reason: 'A stored key alone is not a subscription',
      );
      await b.follow(institution.id, true);
      final received = Completer<void>();
      b.addListener(() {
        if (b.bulletins.isNotEmpty && !received.isCompleted) {
          received.complete();
        }
      });

      final altered = Uint8List.fromList(payload)..[29] ^= 1;
      await expectLater(a.publish(hex(altered)), throwsFormatException);
      expect(a.bulletins, isEmpty);
      expect(b.bulletins, isEmpty);

      await a.publish(hex(payload));
      await received.future.timeout(const Duration(seconds: 5));
      expect(b.bulletins.single.institution, institution.id);
      expect(b.bulletins.single.message.text, 'The trail is open');
      expect(b.chat, isEmpty);
      final restored = MioHere(second, receiverStore);
      addTearDown(restored.dispose);
      await restored.load();
      expect(restored.followed, {institution.id});
      expect(restored.bulletins.single.message.text, 'The trail is open');
    },
  );
}

Future<void> _flush() => Future<void>.delayed(Duration.zero);

Future<(Institution, Uint8List)> _signedBulletin() async {
  final ed25519 = Ed25519();
  final root = await ed25519.newKeyPair();
  final publisher = await ed25519.newKeyPair();
  final rootKey = (await root.extractPublicKey()).bytes;
  final publisherKey = (await publisher.extractPublicKey()).bytes;
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final start = now - 60;
  final end = now + 60;
  final grant = await ed25519.sign([
    ...ascii.encode('MioHere.publisher.v1\x00'),
    ...rootKey,
    ...publisherKey,
    ...uint32(start),
    ...uint32(end),
  ], keyPair: root);
  final institution = Institution.readDirectory(
    jsonEncode({
      'version': 1,
      'institutions': [
        {
          'id': 'test',
          'name': 'Test Institution',
          'root_public_key': hex(rootKey),
          'publishers': [
            {
              'public_key': hex(publisherKey),
              'not_before': start,
              'not_after': end,
              'signature': hex(grant.bytes),
            },
          ],
        },
      ],
    }),
  ).single;
  final text = utf8.encode('The trail is open');
  final data = [
    0x49,
    0x48,
    1,
    3,
    ...digestPrefix(publisherKey, 16),
    ...uint32(now),
    ...uint32(1),
    text.length,
    ...text,
  ];
  final signature = await ed25519.sign([
    ...ascii.encode('MioHere.announcement.v1\x00'),
    ...data,
  ], keyPair: publisher);
  return (institution, Uint8List.fromList([...data, ...signature.bytes]));
}

class _Store implements LocalStore {
  final values = <String, Object>{};

  @override
  Future<int?> getInt(String key) async => values[key] as int?;
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] as List<String>?;
  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = List.of(value);
  }
}

class _Radio implements MeshRadio, HeatmapRadio {
  @override
  bool get supportsHeatmap => true;
  _Radio(int id, this.nextSlot)
    : publicKey = Uint8List.fromList(List.filled(32, id));

  late _Radio other;
  final slots = <String, int>{};
  int nextSlot;
  int channelLimit = 40;
  final _incoming = StreamController<GroupData>.broadcast();
  final _direct = StreamController<DirectData>.broadcast();
  final _connected = StreamController<bool>.broadcast();

  @override
  final Uint8List publicKey;
  @override
  Stream<GroupData> get groups => _incoming.stream;
  @override
  Stream<DirectData> get direct => _direct.stream;
  @override
  Stream<bool> get connected => _connected.stream;
  @override
  Future<void> disconnect() async => _connected.add(false);
  @override
  Future<int> channel(String name, Uint8List key) async =>
      slots.putIfAbsent(name, () {
        if (slots.length >= channelLimit) {
          throw StateError('Radio has no free channel slot for $name');
        }
        return nextSlot++;
      });
  @override
  Future<void> releaseChannel(String name, Uint8List key) async {
    slots.remove(name);
  }

  @override
  Future<void> sendGroup(int slot, Uint8List payload) async {
    final name = slots.entries.singleWhere((entry) => entry.value == slot).key;
    final destination = other.slots[name];
    if (destination != null) {
      other._incoming.add(GroupData(slot: destination, payload: payload));
    }
  }

  @override
  Future<List<Peer>> contacts() async => [
    (id: hex(other.publicKey), name: 'Peer'),
  ];
  @override
  Future<void> sendDirect(String key, String message) async {
    if (key != hex(other.publicKey)) throw StateError('Unknown contact');
    other._direct.add((
      prefix: hex(publicKey.take(6).toList()),
      timestamp: 1,
      text: message,
    ));
  }

  @override
  Future<void> setAdvertLocation(bool enabled) async {}
}

class _FailingIgnoreStore extends _Store {
  bool fail = true;
  @override
  Future<void> setString(String key, String value) async {
    if (key == 'ignored-nodes' && fail) {
      throw StateError('Test storage failure');
    }
    await super.setString(key, value);
  }
}
