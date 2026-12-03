part of 'miohere.dart';

class GroupNotificationSettings {
  const GroupNotificationSettings({
    this.joins = true,
    this.messages = true,
    this.departures = false,
  });
  final bool joins, messages, departures;
  Map<String, bool> toJson() => {
    'joins': joins,
    'messages': messages,
    'departures': departures,
  };
}

typedef GroupMember = ({
  String id,
  String name,
  int lastSeen,
  bool recent,
  bool self,
});

extension InterestGroups on MioHere {
  int heardPeerCount(String tag) => groupMembers(tag)
      .where(
        (peer) =>
            !peer.self && peer.recent && !ignoredNodes.containsKey(peer.id),
      )
      .length;

  GroupNotificationSettings groupNotifications(String tag) =>
      _groupSettings[tag] ?? const GroupNotificationSettings();
  List<GroupMember> groupMembers(String tag) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final key = radio.publicKey;
    final own = key == null ? null : hex(digestPrefix(key, 8));
    return [
      if (joined.contains(tag))
        (
          id: own ?? 'self',
          name: nodeLabel(own ?? 'self'),
          lastSeen: now,
          recent: online,
          self: true,
        ),
      for (final item in (_groupMembers[tag] ?? {}).entries)
        if (item.key != own)
          (
            id: item.key,
            name: nodeLabel(item.key),
            lastSeen: item.value['last_seen'] as int,
            recent:
                online &&
                item.value['present'] == true &&
                now >= (item.value['last_seen'] as int) &&
                now - (item.value['last_seen'] as int) <
                    recentObservationSeconds * 1000,
            self: false,
          ),
    ];
  }

  List<Map<String, dynamic>> groupActivity(String tag) =>
      List.unmodifiable(_groupEvents[tag] ?? []);

  Future<void> setGroupNotifications(
    String tag, {
    bool? joins,
    bool? messages,
    bool? departures,
  }) async {
    if (!isTag(tag)) throw const FormatException('Invalid interest group');
    final old = groupNotifications(tag);
    _groupSettings[tag] = GroupNotificationSettings(
      joins: joins ?? old.joins,
      messages: messages ?? old.messages,
      departures: departures ?? old.departures,
    );
    await store.setString(
      'group-settings',
      jsonEncode({
        for (final item in _groupSettings.entries)
          item.key: item.value.toJson(),
      }),
    );
    notifyGroupState();
  }

  Future<void> loadGroupState() async {
    final settings = await store.getString('group-settings');
    if (settings != null) {
      for (final entry in (jsonDecode(settings) as Map).entries) {
        _groupSettings[entry.key] = GroupNotificationSettings(
          joins: entry.value['joins'] == true,
          messages: entry.value['messages'] == true,
          departures: entry.value['departures'] == true,
        );
      }
    }
    final members = await store.getString('group-members');
    if (members != null) {
      for (final group in (jsonDecode(members) as Map).entries) {
        _groupMembers[group.key] = {
          for (final item in (group.value as Map).entries)
            item.key as String: Map<String, dynamic>.from(item.value as Map)
              ..['present'] = false,
        };
      }
    }
    final events = await store.getString('group-events');
    if (events != null) {
      for (final group in (jsonDecode(events) as Map).entries) {
        _groupEvents[group.key] = [
          for (final item in group.value) Map<String, dynamic>.from(item),
        ];
      }
    }
  }

  Future<void> _saveMembers() {
    final pending = _groupWrites.then((_) async {
      await store.setString('group-members', jsonEncode(_groupMembers));
      await store.setString('group-events', jsonEncode(_groupEvents));
    });
    _groupWrites = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  void _membershipEvent(
    String tag,
    String id,
    String display,
    String kind,
    int phoneTime,
  ) {
    final events = _groupEvents[tag] ??= [];
    events.insert(0, {
      'id': id,
      'name': nodeLabel(id),
      'kind': kind,
      'phone_time': phoneTime,
    });
    if (events.length > 100) events.removeRange(100, events.length);
    final preferences = groupNotifications(tag);
    if (ignoredNodes.containsKey(id)) return;
    if ((kind == 'joined' && preferences.joins) ||
        (kind == 'left' && preferences.departures)) {
      emitIncomingAlert(
        tagChannel(tag),
        '${nodeLabel(id)} ${kind == 'joined' ? 'joined' : 'withdrew from'} #$tag',
      );
    }
  }

  Future<void> observeMember(
    String tag,
    String id,
    String display,
    int phoneTime,
  ) async {
    if (!joined.contains(tag) || exited.contains(tag)) return;
    final members = _groupMembers[tag] ??= {};
    // Observations expire by time, not by a channel participant quota.
    members.removeWhere(
      (_, value) =>
          phoneTime - (value['last_seen'] as int) >=
          recentObservationSeconds * 1000,
    );
    final previous = members[id];
    // Legacy broadcasts may carry a nickname; presentation always uses Node ID.
    final label = nodeLabel(id);
    if (previous != null &&
        previous['last_seen'] == phoneTime &&
        previous['name'] == label &&
        previous['present'] == true) {
      return;
    }
    if (previous == null ||
        previous['withdrawn'] == true ||
        phoneTime - (previous['last_seen'] as int) >=
            recentObservationSeconds * 1000) {
      _membershipEvent(tag, id, label, 'joined', phoneTime);
    }
    members[id] = {
      'name': label,
      'last_seen': phoneTime,
      'present': true,
      'withdrawn': false,
    };
    notifyGroupState();
    await _saveMembers();
  }

  Future<void> syncGroupMembers() async {
    for (final tag in joined.toList()) {
      for (final peer in _peers.entries.toList()) {
        if (peer.value.data.tags.contains(tag)) {
          if (_recent(peer.value.seen)) {
            await observeMember(
              tag,
              peer.key,
              peer.value.data.name,
              peer.value.seen.millisecondsSinceEpoch,
            );
          }
        } else {
          final record = _groupMembers[tag]?[peer.key];
          if (record != null && record['present'] == true) {
            record['present'] = false;
            record['withdrawn'] = true;
            _membershipEvent(
              tag,
              peer.key,
              record['name'] as String,
              'left',
              DateTime.now().millisecondsSinceEpoch,
            );
            notifyGroupState();
            await _saveMembers();
          }
        }
      }
    }
  }
}
