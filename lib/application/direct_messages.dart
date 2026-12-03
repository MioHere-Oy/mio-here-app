part of 'miohere.dart';

enum DirectDelivery { sending, awaitingAck, delivered, unconfirmed, failed }

class NodeProfile {
  NodeProfile(this.id, {this.publicKey, this.lastSeen = 0});
  final String id;
  String? publicKey;
  int lastSeen;
  int avatarId = 0;
  int? outboundRelays;
  String? routeOwner;
  int routeObservedAt = 0;
  final tags = <String>{};
  final memoTags = <String>[];
  Map<String, Object?> toJson() => {
    'id': id,
    'key': publicKey,
    'seen': lastSeen,
    'avatar': avatarId,
    'outbound_relays': outboundRelays,
    'route_owner': routeOwner,
    'route_observed': routeObservedAt,
    'tags': tags.toList(),
    'memos': memoTags,
  };
}

class DirectMessage {
  DirectMessage({
    required this.id,
    required this.text,
    required this.outgoing,
    required this.phoneTime,
    required this.wireTime,
    this.delivery = DirectDelivery.sending,
  });
  final String id, text;
  final bool outgoing;
  final int phoneTime, wireTime;
  DirectDelivery delivery;
  int attempt = 0;
  int? ack, sentAt;
  final ackTokens = <int>{};
  int timeoutMs = 0;
  Map<String, Object?> toJson() => {
    'id': id,
    'text': text,
    'out': outgoing,
    'time': phoneTime,
    'wire': wireTime,
    'state': delivery.name,
    'attempt': attempt,
    'ack': ack,
    'acks': ackTokens.toList(),
    'sent': sentAt,
    'timeout': timeoutMs,
  };
}

class DirectConversation {
  DirectConversation(this.owner, this.peer, this.sourceTag);
  final String owner, peer;
  String? sourceTag;
  final messages = <DirectMessage>[];
  int readIndex = 0;
  String get id => '$owner:$peer';
  Map<String, Object?> toJson() => {
    'owner': owner,
    'peer': peer,
    'tag': sourceTag,
    'read': readIndex,
    'messages': messages.map((m) => m.toJson()).toList(),
  };
}

extension PrivateMessages on MioHere {
  Future<void> refreshNodeRoute(String node) async {
    final profile = nodeProfiles[node];
    final owner = privateOwner;
    if (!online || profile?.publicKey == null || radio is! NodeRouteRadio) {
      return;
    }
    final relays = await (radio as NodeRouteRadio).readOutboundRelays(
      profile!.publicKey!,
    );
    if (owner == null || privateOwner != owner) return;
    profile.outboundRelays = relays;
    profile.routeOwner = owner;
    profile.routeObservedAt = DateTime.now().millisecondsSinceEpoch;
    await savePrivateState();
    notifyGroupState();
  }

  int nodeAvatarId(String node) =>
      privateOwner != null &&
          hex(digestPrefix(fromHex(privateOwner!, 32), 8)) == node
      ? avatarId
      : nodeProfiles[node]?.avatarId ?? 0;

  Future<void> setNodeAvatar(int value) async {
    if (!validNodeAvatar(value)) {
      throw const FormatException('Invalid emoji avatar');
    }
    await store.setInt('node-avatar', value);
    avatarId = value;
    notifyGroupState();
    await announceActiveNodeAvatar();
  }

  Future<void> announceActiveNodeAvatar() async {
    if (privateMessagingReady) {
      final activeTags =
          joined
              .where(
                (tag) =>
                    !exited.contains(tag) &&
                    ((discovering && selectedTags.contains(tag)) ||
                        (chat[tagChannel(tag)]?.any(
                              (message) => message.outgoing,
                            ) ??
                            false) ||
                        privateConversations.any(
                          (conversation) =>
                              conversation.sourceTag == tag &&
                              conversation.messages.any(
                                (message) => message.outgoing,
                              ),
                        )),
              )
              .toList()
            ..sort();
      for (var offset = 0; offset < activeTags.length; offset += 4) {
        await announceNodeIdentity(
          activeTags.sublist(offset, min(offset + 4, activeTags.length)),
        );
      }
    }
  }

  Future<void> syncPrivateContacts() async {
    if (!privateMessagingReady) return;
    for (final contact in await radio.contacts()) {
      final key = fromHex(contact.id, 32);
      final id = hex(digestPrefix(key, 8));
      final profile = nodeProfiles.putIfAbsent(id, () => NodeProfile(id));
      if (profile.publicKey != null && profile.publicKey != contact.id) {
        throw const FormatException('Conflicting node identity');
      }
      profile.publicKey = contact.id;
    }
    await savePrivateState();
    notifyGroupState();
  }

  DirectRadio? get directRadio =>
      radio is DirectRadio ? radio as DirectRadio : null;
  bool get privateMessagingReady =>
      online && (directRadio?.directReady ?? false);
  String? get privateOwner =>
      radio.publicKey == null ? _directOwner : hex(radio.publicKey!);
  List<DirectConversation> get privateConversations {
    final result = _directConversations.values
        .where((c) => c.owner == privateOwner)
        .toList();
    result.sort(
      (a, b) => (b.messages.lastOrNull?.phoneTime ?? 0).compareTo(
        a.messages.lastOrNull?.phoneTime ?? 0,
      ),
    );
    return result;
  }

  int privateUnread(DirectConversation conversation) {
    if (ignoredNodes.containsKey(conversation.peer)) return 0;
    return conversation.messages
        .skip(conversation.readIndex)
        .where((m) => !m.outgoing)
        .length;
  }

  int get unreadPrivate =>
      privateConversations.fold(0, (sum, c) => sum + privateUnread(c));

  List<NodeProfile> channelNodes(String tag) {
    final nodes = <String, NodeProfile>{};
    for (final member in groupMembers(tag)) {
      if (!member.self) {
        nodes[member.id] =
            nodeProfiles[member.id] ??
            NodeProfile(member.id, lastSeen: member.lastSeen);
      }
    }
    for (final entry in chat[tagChannel(tag)] ?? <ChatEntry>[]) {
      if (!entry.outgoing) {
        nodes[entry.sender] =
            nodeProfiles[entry.sender] ??
            NodeProfile(entry.sender, lastSeen: entry.phoneTime ?? 0);
      }
    }
    for (final profile in nodeProfiles.values) {
      if (profile.tags.contains(tag)) nodes[profile.id] = profile;
    }
    return nodes.values.toList()
      ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
  }

  Future<void> rememberNode(
    String id,
    String tag, {
    String? key,
    int? seen,
  }) async {
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(id) || !isTag(tag)) {
      throw const FormatException('Invalid node details');
    }
    if (key != null && hex(digestPrefix(fromHex(key, 32), 8)) != id) {
      throw const FormatException(
        'Node identity does not match its public key',
      );
    }
    final profile = nodeProfiles.putIfAbsent(id, () => NodeProfile(id));
    if (profile.publicKey != null && key != null && profile.publicKey != key) {
      throw const FormatException('Conflicting node identity');
    }
    profile.publicKey ??= key;
    profile.tags.add(tag);
    profile.lastSeen = max(
      profile.lastSeen,
      seen ?? DateTime.now().millisecondsSinceEpoch,
    );
    notifyGroupState();
    await savePrivateState();
  }

  Future<void> setNodeMemoTags(String id, Iterable<String> labels) async {
    final values = labels
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet()
        .toList();
    if (values.length > 16 ||
        values.any((s) => s.runes.length > 32 || s.contains('\n'))) {
      throw const FormatException(
        'Use up to 16 memo tags, each within 32 characters',
      );
    }
    final profile = nodeProfiles[id];
    if (profile == null) throw StateError('Node details are not available yet');
    final previous = profile.memoTags.toList();
    profile.memoTags
      ..clear()
      ..addAll(values);
    try {
      await savePrivateState();
    } catch (_) {
      profile.memoTags
        ..clear()
        ..addAll(previous);
      notifyGroupState();
      rethrow;
    }
    notifyGroupState();
  }

  Future<void> loadDirectState() async {
    final raw = await store.getString('direct-messages');
    if (raw == null) return;
    final saved = jsonDecode(raw) as Map;
    if (saved['schema'] != 1) {
      throw const FormatException('Invalid private message history');
    }
    _directOwner = saved['owner'] as String?;
    for (final p in saved['nodes'] as List) {
      final id = p['id'] as String, key = p['key'] as String?;
      if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(id) ||
          (key != null && hex(digestPrefix(fromHex(key, 32), 8)) != id)) {
        throw const FormatException('Invalid stored node identity');
      }
      nodeProfiles[id] =
          NodeProfile(id, publicKey: key, lastSeen: p['seen'] as int)
            ..avatarId = validNodeAvatar(p['avatar'] as int? ?? 0)
                ? p['avatar'] as int? ?? 0
                : 0
            ..outboundRelays = p['outbound_relays'] as int?
            ..routeOwner = p['route_owner'] as String?
            ..routeObservedAt = p['route_observed'] as int? ?? 0
            ..tags.addAll((p['tags'] as List).cast<String>())
            ..memoTags.addAll((p['memos'] as List).cast<String>());
    }
    for (final c in saved['conversations'] as List) {
      final conversation = DirectConversation(
        c['owner'] as String,
        c['peer'] as String,
        c['tag'] as String?,
      );
      fromHex(conversation.owner, 32);
      if (!nodeProfiles.containsKey(conversation.peer)) {
        throw const FormatException('Missing private message node identity');
      }
      for (final m in c['messages'] as List) {
        var state = DirectDelivery.values.byName(m['state'] as String);
        if (state == DirectDelivery.sending ||
            state == DirectDelivery.awaitingAck) {
          state = DirectDelivery.unconfirmed;
        }
        conversation.messages.add(
          DirectMessage(
              id: m['id'] as String,
              text: m['text'] as String,
              outgoing: m['out'] as bool,
              phoneTime: m['time'] as int,
              wireTime: m['wire'] as int,
              delivery: state,
            )
            ..attempt = m['attempt'] as int
            ..ack = m['ack'] as int?
            ..sentAt = m['sent'] as int?
            ..timeoutMs = m['timeout'] as int,
        );
        conversation.messages.last.ackTokens.addAll(
          (m['acks'] as List? ?? [if (m['ack'] != null) m['ack']]).cast<int>(),
        );
      }
      conversation.readIndex = (c['read'] as int).clamp(
        0,
        conversation.messages.length,
      );
      _directConversations[conversation.id] = conversation;
    }
  }

  Future<void> savePrivateState() {
    final pending = _directWrites.then(
      (_) => store.setString(
        'direct-messages',
        jsonEncode({
          'schema': 1,
          'owner': _directOwner,
          'nodes': nodeProfiles.values.map((n) => n.toJson()).toList(),
          'conversations': _directConversations.values
              .map((c) => c.toJson())
              .toList(),
        }),
      ),
    );
    _directWrites = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<DirectConversation> openPrivateConversation(
    String peer, {
    String? sourceTag,
  }) async {
    final owner = privateOwner, profile = nodeProfiles[peer];
    if (owner == null) {
      throw StateError(
        'Connect your radio before starting a private conversation',
      );
    }
    if (profile?.publicKey == null) {
      throw StateError(
        'This node has not shared private messaging details yet',
      );
    }
    if (sourceTag != null &&
        (!isTag(sourceTag) || !profile!.tags.contains(sourceTag))) {
      throw const FormatException('Invalid private message source Tag');
    }
    if (hex(digestPrefix(fromHex(owner, 32), 8)) == peer) {
      throw StateError('Choose another node to start a private conversation');
    }
    if (ignoredNodes.containsKey(peer)) {
      throw StateError(
        'Stop ignoring this node before sending a private message',
      );
    }
    final previousOwner = _directOwner;
    _directOwner = owner;
    final id = '$owner:$peer';
    final existing = _directConversations[id];
    final previousSource = existing?.sourceTag;
    final conversation = _directConversations.putIfAbsent(
      id,
      () => DirectConversation(owner, peer, sourceTag),
    );
    conversation.sourceTag ??= sourceTag;
    try {
      await savePrivateState();
    } catch (_) {
      if (existing == null) {
        _directConversations.remove(id);
      } else {
        conversation.sourceTag = previousSource;
      }
      _directOwner = previousOwner;
      notifyInboxState();
      rethrow;
    }
    notifyInboxState();
    return conversation;
  }

  Future<void> markPrivateRead(DirectConversation conversation) async {
    if (conversation.readIndex == conversation.messages.length) return;
    conversation.readIndex = conversation.messages.length;
    await savePrivateState();
    notifyInboxState();
  }

  Future<void> announceNodeIdentity(List<String> tags) async {
    if (!privateMessagingReady || tags.isEmpty) return;
    // Keep the old radio connectable for OTA without emitting an unsupported frame.
    if (radio is NodeAvatarRadio &&
        !(radio as NodeAvatarRadio).supportsNodeAvatars) {
      return;
    }
    final identity = await _next();
    await radio.sendGroup(
      await _channel(discoveryChannel),
      NodeIdentity(
        identity.sender,
        identity.sequence,
        radio.publicKey!,
        tags,
        avatarId: avatarId,
      ).encode(),
    );
  }

  Future<void> receiveNodeIdentity(NodeIdentity packet) async {
    if (radio.publicKey == null ||
        packet.sender == hex(digestPrefix(radio.publicKey!, 8))) {
      return;
    }
    final tags = packet.tags
        .where((t) => joined.contains(t) && !exited.contains(t))
        .toList();
    if (tags.isEmpty) return;
    for (final tag in tags) {
      await rememberNode(packet.sender, tag, key: hex(packet.publicKey));
      nodeProfiles[packet.sender]!.avatarId = packet.avatarId;
      await observeMember(
        tag,
        packet.sender,
        '',
        DateTime.now().millisecondsSinceEpoch,
      );
    }
    await savePrivateState();
    if (!ignoredNodes.containsKey(packet.sender) && privateMessagingReady) {
      await directRadio!.registerDirectPeer(hex(packet.publicKey));
    }
  }

  Future<void> sendPrivate(DirectConversation conversation, String text) async {
    text = text.trim();
    final bytes = utf8.encode(text);
    if (bytes.isEmpty || bytes.length > 160 || text.contains('\u0000')) {
      throw const FormatException(
        'Use 1–160 UTF-8 bytes without null characters',
      );
    }
    if (!privateMessagingReady || conversation.owner != privateOwner) {
      throw StateError('Connect the radio used for this private conversation');
    }
    if (ignoredNodes.containsKey(conversation.peer)) {
      throw StateError(
        'Stop ignoring this node before sending a private message',
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final previous =
        conversation.messages.where((m) => m.outgoing).lastOrNull?.wireTime ??
        0;
    final message = DirectMessage(
      id: '${now}_${_random.nextInt(0x7fffffff)}',
      text: text,
      outgoing: true,
      phoneTime: now,
      wireTime: max(now ~/ 1000, previous + 1),
    );
    conversation.messages.add(message);
    try {
      await savePrivateState();
    } catch (_) {
      conversation.messages.remove(message);
      notifyInboxState();
      rethrow;
    }
    notifyInboxState();
    await _transmitPrivate(conversation, message);
  }

  Future<void> retryPrivate(
    DirectConversation conversation,
    DirectMessage message,
  ) async {
    if (!message.outgoing ||
        ![
          DirectDelivery.failed,
          DirectDelivery.unconfirmed,
        ].contains(message.delivery)) {
      return;
    }
    if (!privateMessagingReady || conversation.owner != privateOwner) {
      throw StateError('Connect the radio used for this private conversation');
    }
    if (ignoredNodes.containsKey(conversation.peer)) {
      throw StateError(
        'Stop ignoring this node before sending a private message',
      );
    }
    final previousState = message.delivery, previousAck = message.ack;
    _directTimers.remove(message.id)?.cancel();
    final previousAttempt = message.attempt;
    if (previousAttempt >= 3 && utf8.encode(message.text).length > 158) {
      throw const FormatException(
        'This message is too long to retry again. Send a shorter message.',
      );
    }
    if (previousAttempt >= 255) {
      throw StateError('Send this text as a new message');
    }
    message.attempt = message.attempt + 1;
    message.delivery = DirectDelivery.sending;
    message.ack = null;
    try {
      await savePrivateState();
    } catch (_) {
      message.delivery = previousState;
      message.attempt = previousAttempt;
      message.ack = previousAck;
      notifyInboxState();
      rethrow;
    }
    notifyInboxState();
    await _transmitPrivate(conversation, message);
  }

  Future<void> _transmitPrivate(
    DirectConversation conversation,
    DirectMessage message,
  ) async {
    final generation = _epoch, attempt = message.attempt;
    try {
      final profile = nodeProfiles[conversation.peer]!;
      final r = directRadio!;
      message.sentAt = DateTime.now().millisecondsSinceEpoch;
      await r.registerDirectPeer(profile.publicKey!);
      final receipt = await r.transmitDirect(
        profile.publicKey!,
        message.text,
        message.wireTime,
        attempt: attempt,
      );
      if (generation != _epoch ||
          conversation.owner != privateOwner ||
          message.attempt != attempt) {
        return;
      }
      message.ack = receipt.ack;
      message.ackTokens.add(receipt.ack);
      message.timeoutMs = receipt.timeoutMs;
      if (message.delivery != DirectDelivery.delivered) {
        message.delivery = DirectDelivery.awaitingAck;
      }
      final early = _earlyDirectAcks.remove(receipt.ack);
      if (early != null && early >= message.sentAt!) {
        message.delivery = DirectDelivery.delivered;
      }
      if (message.delivery == DirectDelivery.awaitingAck) {
        _directTimers[message.id]?.cancel();
        _directTimers[message.id] = Timer(
          Duration(milliseconds: receipt.timeoutMs),
          () {
            _directTimers.remove(message.id);
            if (message.delivery != DirectDelivery.awaitingAck) return;
            message.delivery = DirectDelivery.unconfirmed;
            if (message.attempt < 3 &&
                privateMessagingReady &&
                conversation.owner == privateOwner &&
                !ignoredNodes.containsKey(conversation.peer)) {
              unawaited(retryPrivate(conversation, message).catchError(report));
              return;
            }
            notifyInboxState();
            unawaited(savePrivateState().catchError(report));
          },
        );
      }
      await savePrivateState();
    } catch (_) {
      if (generation == _epoch && message.delivery == DirectDelivery.sending) {
        message.delivery = DirectDelivery.failed;
        await savePrivateState();
      }
    }
    notifyInboxState();
  }

  Future<void> receiveDirectAck(DirectAck ack) async {
    if (!online) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final matches = [
      for (final c in privateConversations)
        for (final m in c.messages)
          if (m.outgoing &&
              m.ackTokens.contains(ack.ack) &&
              m.sentAt != null &&
              now >= m.sentAt! &&
              now - m.sentAt! <= m.timeoutMs + 30000 &&
              [
                DirectDelivery.awaitingAck,
                DirectDelivery.unconfirmed,
                DirectDelivery.sending,
              ].contains(m.delivery))
            m,
    ];
    if (matches.length == 1) {
      matches.single.delivery = DirectDelivery.delivered;
      _directTimers.remove(matches.single.id)?.cancel();
      await savePrivateState();
      notifyInboxState();
    } else if (matches.isEmpty &&
        privateConversations.any(
          (c) => c.messages.any(
            (m) =>
                m.outgoing &&
                m.delivery == DirectDelivery.sending &&
                m.sentAt != null,
          ),
        )) {
      _earlyDirectAcks.removeWhere((_, t) => now - t > 30000);
      if (_earlyDirectAcks.length >= 32) {
        _earlyDirectAcks.remove(_earlyDirectAcks.keys.first);
      }
      _earlyDirectAcks[ack.ack] = now;
    }
  }

  Future<void> receiveDirectText(DirectData packet) async {
    if (!online ||
        packet.text.isEmpty ||
        utf8.encode(packet.text).length > 160) {
      return;
    }
    var matches = nodeProfiles.values
        .where((p) => p.publicKey?.startsWith(packet.prefix) == true)
        .toList();
    if (matches.isEmpty && privateMessagingReady) {
      await syncPrivateContacts();
      matches = nodeProfiles.values
          .where((p) => p.publicKey?.startsWith(packet.prefix) == true)
          .toList();
    }
    if (matches.length != 1 || ignoredNodes.containsKey(matches.single.id)) {
      return;
    }
    final profile = matches.single;
    final owner = privateOwner!;
    final conversation = _directConversations.putIfAbsent(
      '$owner:${profile.id}',
      () => DirectConversation(owner, profile.id, profile.tags.firstOrNull),
    );
    if (conversation.messages.any(
      (m) =>
          !m.outgoing &&
          m.wireTime == packet.timestamp &&
          m.text == packet.text,
    )) {
      return;
    }
    _directOwner = owner;
    final now = DateTime.now().millisecondsSinceEpoch;
    conversation.messages.add(
      DirectMessage(
        id: '${now}_${_random.nextInt(0x7fffffff)}',
        text: packet.text,
        outgoing: false,
        phoneTime: now,
        wireTime: packet.timestamp,
        delivery: DirectDelivery.delivered,
      ),
    );
    await savePrivateState();
    notifyInboxState();
    emitIncomingAlert(
      conversation.id,
      'Private message · ${nodeLabel(profile.id)}',
    );
  }

  void disconnectPrivateMessages() {
    _earlyDirectAcks.clear();
    for (final t in _directTimers.values) {
      t.cancel();
    }
    _directTimers.clear();
    for (final c in _directConversations.values) {
      for (final m in c.messages) {
        if (m.delivery == DirectDelivery.sending ||
            m.delivery == DirectDelivery.awaitingAck) {
          m.delivery = DirectDelivery.unconfirmed;
        }
      }
    }
    unawaited(savePrivateState().catchError(report));
  }
}
