import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/miohere.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/direct.dart';
import 'package:miohere_app/protocol/wire.dart';
import 'support/direct_fakes.dart';

void main() {
  late DirectTestRadio radio;
  late DirectTestStore store;
  late MioHere app;
  setUp(() async {
    radio = DirectTestRadio();
    store = DirectTestStore();
    app = MioHere(radio, store);
    app.joined.add('hiking');
    await app.setupRadio();
    await app.rememberNode(radio.peer, 'hiking', key: hex(radio.peerKey));
  });
  tearDown(() async {
    app.dispose();
    await radio.close();
  });

  test(
    'emoji choice and received identity persist without changing node keys',
    () async {
      await app.setNodeAvatar(7);
      expect(await store.getInt('node-avatar'), 7);
      await expectLater(app.setNodeAvatar(65535), throwsFormatException);
      expect(app.avatarId, 7);
      final identity = NodeIdentity(radio.peer, 91, radio.peerKey, [
        'hiking',
      ], avatarId: 12);
      await app.receiveNodeIdentity(identity);
      expect(app.nodeProfiles[radio.peer]!.avatarId, 12);
      expect(app.nodeProfiles[radio.peer]!.publicKey, hex(radio.peerKey));
      final restored = MioHere(radio, store);
      await restored.load();
      expect(restored.avatarId, 7);
      expect(restored.nodeProfiles[radio.peer]!.avatarId, 12);
      restored.dispose();
    },
  );

  test(
    'storage failure cannot create phantom sends, threads or saved memo labels',
    () async {
      store.failWrites = true;
      await expectLater(
        app.openPrivateConversation(radio.peer, sourceTag: 'hiking'),
        throwsStateError,
      );
      expect(app.privateConversations, isEmpty);
      store.failWrites = false;
      final c = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      await app.setNodeMemoTags(radio.peer, ['kept']);
      store.failWrites = true;
      await expectLater(
        app.sendPrivate(c, 'not transmitted'),
        throwsStateError,
      );
      expect(c.messages, isEmpty);
      expect(radio.sentDirect, isEmpty);
      await expectLater(
        app.setNodeMemoTags(radio.peer, ['unsaved']),
        throwsStateError,
      );
      expect(app.nodeProfiles[radio.peer]!.memoTags, ['kept']);
      store.failWrites = false;
    },
  );
  test(
    'native send command, receipt and ACK are distinct and preserve emoji bytes',
    () {
      final command = directTextCommand(
        hex(radio.peerKey),
        'Hello 👋',
        1800000000,
        attempt: 2,
      );
      expect(command.take(3), [2, 0, 2]);
      expect(read32(command, 3), 1800000000);
      expect(command.sublist(7, 13), radio.peerKey.take(6));
      expect(
        decodeDirectReceipt(
          Uint8List.fromList([6, 1, ...uint32(42), ...uint32(15000)]),
        ),
        (ack: 42, timeoutMs: 15000),
      );
      expect(
        decodeDirectAck(
          Uint8List.fromList([6, 1, ...uint32(42), ...uint32(15000)]),
        ),
        isNull,
      );
      expect(
        () => decodeDirectReceipt(
          Uint8List.fromList([0x82, ...uint32(42), ...uint32(120)]),
        ),
        throwsFormatException,
      );
      expect(
        () => directTextCommand(hex(radio.peerKey), 'x' * 161, 1),
        throwsFormatException,
      );
      expect(
        () => directTextCommand(hex(radio.peerKey), 'a\u0000b', 1),
        throwsFormatException,
      );
    },
  );
  test(
    'plain incoming v3 uses standard MeshCore framing and rejects CLI data',
    () {
      final frame = Uint8List.fromList([
        16,
        0,
        0,
        0,
        ...radio.peerKey.take(6),
        255,
        0,
        ...uint32(77),
        72,
        105,
      ]);
      expect(decodeDirectMessage(frame), (
        prefix: hex(radio.peerKey.take(6).toList()),
        timestamp: 77,
        text: 'Hi',
      ));
      frame[11] = 1;
      expect(decodeDirectMessage(frame), isNull);
    },
  );
  test(
    'radio acceptance never means delivered; only the matching ACK changes state',
    () async {
      final c = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      await app.sendPrivate(c, 'hello');
      final m = c.messages.single;
      expect(m.delivery, DirectDelivery.awaitingAck);
      await app.receiveDirectAck((ack: m.ack! + 1, roundTripMs: 1));
      expect(m.delivery, DirectDelivery.awaitingAck);
      await app.receiveDirectAck((ack: m.ack!, roundTripMs: 10));
      expect(m.delivery, DirectDelivery.delivered);
      await app.receiveDirectAck((ack: m.ack!, roundTripMs: 10));
      expect(c.messages, hasLength(1));
    },
  );
  test('ACK racing the send response is retained', () async {
    radio.ackEarly = true;
    final c = await app.openPrivateConversation(
      radio.peer,
      sourceTag: 'hiking',
    );
    await app.sendPrivate(c, 'race');
    expect(c.messages.single.delivery, DirectDelivery.delivered);
  });
  test(
    'timeout is uncertain, retry uses MeshCore attempt without duplicating history',
    () async {
      radio.timeoutMs = 5;
      final c = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      await app.sendPrivate(c, 'retry');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(c.messages.single.delivery, DirectDelivery.unconfirmed);
      expect(radio.sentDirect, hasLength(4));
      radio.timeoutMs = 100000;
      await app.retryPrivate(c, c.messages.single);
      expect(c.messages, hasLength(1));
      expect(radio.sentDirect[1].attempt, 1);
      expect(radio.sentDirect[1].stamp, radio.sentDirect[0].stamp);
      await app.receiveDirectAck((
        ack: c.messages.single.ack!,
        roundTripMs: 10,
      ));
      expect(c.messages.single.delivery, DirectDelivery.delivered);
    },
  );
  test('rejected send remains visible and retry succeeds', () async {
    radio.reject = true;
    final c = await app.openPrivateConversation(
      radio.peer,
      sourceTag: 'hiking',
    );
    await app.sendPrivate(c, 'keep me');
    expect(c.messages.single.delivery, DirectDelivery.failed);
    radio.reject = false;
    await app.retryPrivate(c, c.messages.single);
    expect(c.messages.single.text, 'keep me');
    expect(c.messages.single.delivery, DirectDelivery.awaitingAck);
  });
  test(
    'source Tag and local memo labels survive reload; pending never becomes delivered',
    () async {
      final c = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      await app.rememberNode(radio.peer, 'cycling');
      expect(
        await app.openPrivateConversation(radio.peer, sourceTag: 'cycling'),
        same(c),
      );
      await app.setNodeMemoTags(radio.peer, [
        'Antenna test',
        'Antenna test',
        'Weekend',
      ]);
      await app.sendPrivate(c, 'persist');
      final loaded = MioHere(radio, store);
      addTearDown(loaded.dispose);
      await loaded.load();
      expect(loaded.privateConversations.single.sourceTag, 'hiking');
      expect(loaded.nodeProfiles[radio.peer]!.memoTags, [
        'Antenna test',
        'Weekend',
      ]);
      expect(
        loaded.privateConversations.single.messages.single.delivery,
        DirectDelivery.unconfirmed,
      );
    },
  );
  test(
    'incoming messages use phone receipt time, deduplicate and respect local ignore',
    () async {
      final packet = (
        prefix: hex(radio.peerKey.take(6).toList()),
        timestamp: 4,
        text: 'incoming',
      );
      await app.receiveDirectText(packet);
      await app.receiveDirectText(packet);
      final c = app.privateConversations.single;
      expect(c.messages, hasLength(1));
      expect(c.messages.single.phoneTime, greaterThan(1700000000000));
      expect(app.unreadPrivate, 1);
      await app.markPrivateRead(c);
      expect(app.unreadPrivate, 0);
      await app.ignoreNode(radio.peer, IgnoreReason.harassment, '');
      await app.receiveDirectText((
        prefix: packet.prefix,
        timestamp: 5,
        text: 'blocked',
      ));
      expect(c.messages, hasLength(1));
      await expectLater(app.sendPrivate(c, 'blocked send'), throwsStateError);
      await app.stopIgnoring(radio.peer);
      await app.receiveDirectText((
        prefix: packet.prefix,
        timestamp: 6,
        text: 'new',
      ));
      expect(app.unreadPrivate, 1);
    },
  );
  test(
    'contact-only native MeshCore private messages have no invented Tag source',
    () async {
      app.nodeProfiles.clear();
      await app.receiveDirectText((
        prefix: hex(radio.peerKey.take(6).toList()),
        timestamp: 8,
        text: 'native',
      ));
      expect(app.privateConversations.single.sourceTag, isNull);
      expect(app.privateConversations.single.messages.single.text, 'native');
    },
  );
  test(
    'disconnect cannot leave pending delivery or leak sessions across local radios',
    () async {
      final c = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      radio.receipt = Completer<DirectReceipt>();
      final sending = app.sendPrivate(c, 'disconnect');
      await Future<void>.delayed(Duration.zero);
      await radio.disconnect();
      radio.receipt!.complete((ack: 777, timeoutMs: 100000));
      await sending;
      expect(c.messages.single.delivery, DirectDelivery.unconfirmed);
      radio.key = Uint8List.fromList(List.filled(32, 3));
      expect(app.privateConversations, isEmpty);
      await expectLater(app.sendPrivate(c, 'wrong identity'), throwsStateError);
    },
  );
  test(
    'node identity is key-bound and preserves private-channel routing context',
    () {
      final encoded = NodeIdentity(radio.peer, 9, radio.peerKey, [
        'cycling',
        'hiking',
      ], avatarId: 12).encode();
      final decoded = TagPacket.decode(encoded) as NodeIdentity;
      expect(decoded.avatarId, 12);
      expect(decoded.tags, ['cycling', 'hiking']);
      encoded[48] = 255;
      encoded[49] = 255;
      expect(TagPacket.decode(encoded), isNull);
      encoded[48] = 12;
      encoded[49] = 0;
      encoded[16] ^= 1;
      expect(TagPacket.decode(encoded), isNull);
    },
  );
  test(
    'an earlier-attempt ACK during retry confirms the same logical message',
    () async {
      final c = await app.openPrivateConversation(
        radio.peer,
        sourceTag: 'hiking',
      );
      await app.sendPrivate(c, 'late acknowledgement');
      final m = c.messages.single, oldAck = c.messages.single.ack!;
      m.delivery = DirectDelivery.unconfirmed;
      radio.receipt = Completer<DirectReceipt>();
      final retry = app.retryPrivate(c, m);
      await Future<void>.delayed(Duration.zero);
      await app.receiveDirectAck((ack: oldAck, roundTripMs: 100));
      radio.receipt!.complete((ack: 888, timeoutMs: 100000));
      await retry;
      expect(m.delivery, DirectDelivery.delivered);
      expect(c.messages, hasLength(1));
    },
  );
}
