part of 'miohere.dart';

extension InboxReadState on MioHere {
  int _incomingCount(String channel) =>
      (chat[channel] ?? []).where((m) => !m.outgoing).length;

  int unreadCount(String channel) {
    var incoming = 0, count = 0;
    final read = _readChats[channel] ?? 0;
    for (final item in chat[channel] ?? <ChatEntry>[]) {
      if (item.outgoing) continue;
      incoming++;
      if (incoming > read && !isIgnored(channel, item.sender)) {
        count++;
      }
    }
    return count;
  }

  int get unreadChats =>
      joined.fold(0, (sum, tag) => sum + unreadCount(tagChannel(tag)));
  String _bulletinKey(Bulletin item) =>
      '${item.institution}:${item.root}:${item.message.id}';
  bool bulletinUnread(Bulletin item) =>
      !_readBulletins.contains(_bulletinKey(item));
  int get unreadBulletins => bulletins
      .where(
        (item) =>
            followed.contains(item.institution) &&
            trusted[item.institution]?.root == item.root &&
            bulletinUnread(item),
      )
      .length;

  Future<void> loadReadState() async {
    final draftData = await store.getString('message-drafts');
    if (draftData != null) {
      drafts.addAll(Map<String, String>.from(jsonDecode(draftData) as Map));
    }
    final saved = await store.getString('read-state');
    if (saved == null) {
      // Migration: existing history was already accessible before badges existed.
      for (final channel in chat.keys) {
        _readChats[channel] = _incomingCount(channel);
      }
      _readBulletins.addAll(bulletins.map(_bulletinKey));
      await _saveReadState();
      return;
    }
    final data = jsonDecode(saved) as Map;
    for (final entry in (data['channels'] as Map? ?? {}).entries) {
      if (entry.key is String && entry.value is int && entry.value >= 0) {
        _readChats[entry.key] = min(
          entry.value as int,
          _incomingCount(entry.key),
        );
      }
    }
    _readBulletins.addAll(
      (data['bulletins'] as List? ?? []).whereType<String>(),
    );
  }

  Future<void> saveDraft(String channel, String text) {
    if ((drafts[channel] ?? '') == text) return Future.value();
    if (text.isEmpty) {
      drafts.remove(channel);
    } else {
      drafts[channel] = text;
    }
    final pending = _readWrites.then(
      (_) => store.setString('message-drafts', jsonEncode(drafts)),
    );
    _readWrites = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<void> markConversationRead(String channel) async {
    final count = _incomingCount(channel);
    if ((_readChats[channel] ?? 0) == count) return;
    _readChats[channel] = count;
    notifyInboxState();
    await _saveReadState();
  }

  Future<void> markBulletinRead(Bulletin item) async {
    if (!_readBulletins.add(_bulletinKey(item))) return;
    notifyInboxState();
    await _saveReadState();
  }

  Future<void> markAllBulletinsRead() async {
    _readBulletins.addAll(
      bulletins
          .where(
            (item) =>
                followed.contains(item.institution) &&
                trusted[item.institution]?.root == item.root,
          )
          .map(_bulletinKey),
    );
    notifyInboxState();
    await _saveReadState();
  }

  Future<void> _saveReadState() {
    final pending = _readWrites.then(
      (_) => store.setString(
        'read-state',
        jsonEncode({
          'channels': _readChats,
          'bulletins': _readBulletins.toList(),
        }),
      ),
    );
    _readWrites = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }
}
