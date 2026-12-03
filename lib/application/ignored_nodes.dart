part of 'miohere.dart';

enum IgnoreReason {
  abusiveLanguage('abusive_language', 'Abusive language'),
  harassment('harassment', 'Harassment'),
  spam('spam', 'Spam or advertising'),
  disruption('disruption', 'Repeated disruption'),
  other('other', 'Other reason');

  const IgnoreReason(this.code, this.label);
  final String code, label;
}

class IgnoredNode {
  const IgnoredNode(
    this.id,
    this.reason,
    this.note,
    this.createdAt,
    this.updatedAt,
  );
  final String id, note;
  final IgnoreReason reason;
  final int createdAt, updatedAt;
  Map<String, Object> toJson() => {
    'id': id,
    'reason': reason.code,
    'note': note,
    'created_at': createdAt,
    'updated_at': updatedAt,
  };
}

extension LocalBlacklist on MioHere {
  bool isIgnored(String channel, String sender) =>
      ignoredNodes.containsKey(sender) || muted.contains('$channel:$sender');

  List<ChatEntry> visibleChat(String channel) =>
      (chat[channel] ?? <ChatEntry>[])
          .where((entry) => entry.outgoing || !isIgnored(channel, entry.sender))
          .toList();

  Future<void> loadIgnoredNodes() async {
    final data = await store.getString('ignored-nodes');
    if (data == null) return;
    final raw = jsonDecode(data) as Map;
    if (raw['schema'] != 1) {
      throw const FormatException('Invalid local blacklist');
    }
    for (final item in raw['entries'] as List) {
      final id = item['id'] as String;
      final reason = IgnoreReason.values.firstWhere(
        (r) => r.code == item['reason'],
      );
      if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(id)) {
        throw const FormatException('Invalid ignored node');
      }
      ignoredNodes[id] = IgnoredNode(
        id,
        reason,
        item['note'] as String,
        item['created_at'] as int,
        item['updated_at'] as int,
      );
    }
  }

  Future<void> ignoreNode(String id, IgnoreReason reason, String note) {
    note = note.trim();
    if (!RegExp(r'^[a-f0-9]{16}$').hasMatch(id)) {
      throw const FormatException('Invalid ignored node');
    }
    if (note.length > 500) {
      throw const FormatException('Keep the reason within 500 characters');
    }
    if (reason == IgnoreReason.other && note.isEmpty) {
      throw const FormatException('Write a reason or select a preset');
    }
    final text = note;
    return _updateIgnored((next) {
      final now = DateTime.now().millisecondsSinceEpoch;
      next[id] = IgnoredNode(id, reason, text, next[id]?.createdAt ?? now, now);
    });
  }

  Future<void> stopIgnoring(String id) =>
      _updateIgnored((next) => next.remove(id));

  Future<void> _updateIgnored(void Function(Map<String, IgnoredNode>) change) {
    final write = _ignoredWrites.then((_) async {
      final next = Map<String, IgnoredNode>.from(ignoredNodes);
      change(next);
      await store.setString(
        'ignored-nodes',
        jsonEncode({
          'schema': 1,
          'entries': next.values.map((n) => n.toJson()).toList(),
        }),
      );
      ignoredNodes
        ..clear()
        ..addAll(next);
      notifyInboxState();
    });
    _ignoredWrites = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }
}
