import '../domain/tag_heatmap.dart';
import '../domain/node_avatar.dart';
import 'user_error.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'store.dart';

import '../domain/mesh.dart';
import '../protocol/institutions.dart';
import '../protocol/wire.dart';
part 'groups.dart';
part 'read_state.dart';
part 'feed_browsing.dart';
part 'heatmap.dart';
part 'ignored_nodes.dart';
part 'private_receive.dart';
part 'business_settings.dart';
part 'direct_messages.dart';

typedef ChatEntry = ({
  String sender,
  String name,
  String text,
  bool outgoing,
  int? phoneTime,
});

typedef IncomingAlert = ({String conversation, String text});
typedef Bulletin = ({
  String institution,
  String root,
  Announcement message,
  int? phoneTime,
});

class MioHere extends ChangeNotifier {
  MioHere(
    this.radio,
    this.store, {
    SubscriptionAuthority? authority,
    this.isDemo = false,
  }) : authority = authority ?? SubscriptionAuthority.configured() {
    if (radio is BusinessStateRadio) {
      _subscriptions.add(
        (radio as BusinessStateRadio).businessStateChanges.listen(
          (_) => notifyListeners(),
        ),
      );
    }
    _subscriptions.add(
      radio.direct.listen(
        (packet) => unawaited(_guard(() => receiveDirectText(packet))),
        onError: (Object error) => report(error),
      ),
    );
    if (radio is DirectRadio) {
      _subscriptions.add(
        (radio as DirectRadio).directAcknowledgements.listen(
          (ack) => unawaited(_guard(() => receiveDirectAck(ack))),
        ),
      );
    }
    _subscriptions.add(
      radio.groups.listen(
        (packet) => unawaited(_guard(() => _receive(packet))),
        onError: (Object error) => report(error),
      ),
    );
    _subscriptions.add(
      radio.connected.listen((connected) {
        if (connected) notifyListeners();
        if (!connected) {
          _epoch++;
          disconnectPrivateMessages();
          _slots.clear();
          _peers.clear();
          for (final group in _groupMembers.values) {
            for (final member in group.values) {
              member['present'] = false;
            }
          }
          discovering = false;
          _refresh?.cancel();
          _expiry?.cancel();
          _expiry = null;
          notifyListeners();
        }
      }),
    );
  }

  final MeshRadio radio;
  final bool isDemo;
  final nodeProfiles = <String, NodeProfile>{};
  final _directConversations = <String, DirectConversation>{};
  final _directTimers = <String, Timer>{};
  final _earlyDirectAcks = <int, int>{};
  Future<void> _directWrites = Future.value();
  String? _directOwner;
  final LocalStore store;
  final SubscriptionAuthority authority;
  void notifyGroupState() => notifyListeners();
  void notifyInboxState() => notifyListeners();
  final _subscriptions = <StreamSubscription<Object?>>[];
  final tags = <String>{};
  final selectedTags = <String>{};
  final joined = <String>{};
  final exited = <String>{};
  final muted = <String>{};
  final ignoredNodes = <String, IgnoredNode>{};
  Future<void> _ignoredWrites = Future.value();
  final trusted = <String, Institution>{};
  final followed = <String>{};
  final savedRadios = <String, String>{};
  String? lastRadioId;
  int avatarId = 0;
  final chat = <String, List<ChatEntry>>{};
  final bulletins = <Bulletin>[];
  final feedCategories = <String, String>{};
  final drafts = <String, String>{};
  final heatmap = TagHeatmap();
  bool contributeHeatmap = false;
  bool advancedMode = false;
  int announcementSeconds = 40;
  int recentObservationSeconds = 120;
  int heatmapScale = 0;
  HeatCell? _heatCell;
  DateTime? _heatFix;
  bool _heatWithdrawPending = false;
  final _readChats = <String, int>{};
  final _readBulletins = <String>{};
  Future<void> _readWrites = Future.value();
  final _slots = <String, int>{};
  final _joining = <String, int>{};
  final _peers = <String, ({Interest data, DateTime seen})>{};
  final _seen = <String>{};
  final _privateReceived = <String, int>{};
  final _privateOrder = <String, (int, int)>{};
  Future<void> _privateReceiveWrites = Future.value();
  int _privateHeatSequence = 0;
  final _bulletinSeen = <String>{};
  final _groupMembers = <String, Map<String, Map<String, dynamic>>>{};
  final _groupEvents = <String, List<Map<String, dynamic>>>{};
  final _groupSettings = <String, GroupNotificationSettings>{};
  Future<void> _groupWrites = Future.value();
  final _random = Random();
  final _alerts = StreamController<String>.broadcast();
  Stream<String> get alerts => _alerts.stream;
  final _incomingAlerts = StreamController<IncomingAlert>.broadcast();
  Stream<IncomingAlert> get incomingAlerts => _incomingAlerts.stream;
  void emitIncomingAlert(String conversation, String text) {
    _alerts.add(text);
    _incomingAlerts.add((conversation: conversation, text: text));
  }

  bool alertOnBulletin = false;
  String? notice;
  bool discovering = false;
  bool get online => radio.publicKey != null;
  bool get shareLocation => false;
  int _epoch = 0;
  Timer? _refresh;
  Timer? _expiry;
  Future<void> _sequenceQueue = Future.value();
  Future<void> _discoveryWrites = Future.value();
  Future<void> _announcementQueue = Future.value();
  Future<void> _historyWrites = Future.value();

  @override
  void dispose() {
    for (final timer in _directTimers.values) {
      timer.cancel();
    }
    _refresh?.cancel();
    _expiry?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_alerts.close());
    unawaited(_incomingAlerts.close());
    super.dispose();
  }

  Future<void> load() async {
    await loadDirectState();
    await loadBusinessSettings();
    await loadGroupState();
    tags.addAll(await store.getStringList('tags') ?? []);
    selectedTags.addAll(
      await store.getStringList('public-tags') ?? tags.take(4),
    );
    joined.addAll(await store.getStringList('joined') ?? []);
    exited.addAll(await store.getStringList('exited') ?? []);
    joined.removeAll(exited);
    muted.addAll(await store.getStringList('muted') ?? []);
    await loadIgnoredNodes();
    await loadPrivateReceiveState();
    followed.addAll(await store.getStringList('followed') ?? []);
    final radios = await store.getString('saved-radios');
    if (radios != null) {
      savedRadios.addAll(Map<String, String>.from(jsonDecode(radios) as Map));
    }
    lastRadioId = await store.getString('last-radio-id');
    final savedAvatar = await store.getInt('node-avatar') ?? 0;
    avatarId = validNodeAvatar(savedAvatar) ? savedAvatar : 0;
    alertOnBulletin = (await store.getInt('bulletin-alerts') ?? 0) == 1;
    final institutions = await store.getString('trusted');
    if (institutions != null) {
      for (final institution in await Institution.restoreStoredMaterial(
        institutions,
        authority: authority,
      )) {
        trusted[institution.id] = institution;
      }
    }
    final history = await store.getString('chats');
    if (history != null) {
      for (final item in (jsonDecode(history) as Map).entries) {
        if (!item.key.toString().startsWith('#miohere-tag-')) continue;
        chat[item.key] = [
          for (final message in item.value)
            (
              sender: message['sender'] as String,
              name: nodeLabel(message['sender'] as String),
              text: message['text'] as String,
              outgoing: message['outgoing'] as bool,
              phoneTime: message['phone_time'] as int?,
            ),
        ];
      }
    }
    for (final encoded in await store.getStringList('bulletins') ?? []) {
      final record = jsonDecode(encoded) as List;
      final message = Announcement.decode(fromHex(record[2] as String));
      final institution = trusted[record[0]];
      if (message != null &&
          institution != null &&
          followed.contains(institution.id) &&
          institution.root == record[1] &&
          await message.verify([institution], DateTime.now()) != null &&
          _bulletinSeen.add(message.id)) {
        bulletins.add((
          institution: record[0] as String,
          root: record[1] as String,
          message: message,
          phoneTime: record.length > 3 ? record[3] as int? : null,
        ));
      }
    }
    contributeHeatmap = (await store.getInt('heatmap-contribute') ?? 0) == 1;
    heatmapScale = (await store.getInt('heatmap-scale') ?? 0).clamp(
      0,
      HeatCell.scalesKm.length - 1,
    );
    _heatWithdrawPending = (await store.getInt('heatmap-withdraw') ?? 0) == 1;
    await loadFeedCategories();
    await loadReadState();
    notifyListeners();
  }

  void report(Object error) {
    notice = userError(error);
    notifyListeners();
  }

  Future<void> _guard(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (error) {
      report(error);
    }
  }

  Future<void> setupRadio() async {
    if (radio.publicKey != null) _directOwner = hex(radio.publicKey!);
    await syncPrivateContacts();
    await radio.setAdvertLocation(false);
    if (_heatWithdrawPending) {
      await _announceHeatmap(await _channel(discoveryChannel), false);
    }
    if (joined.isNotEmpty) await _channel(discoveryChannel);
    if (joined.isNotEmpty) _ensureObservationTimer();
    // An exit is phone history, not permission to delete a channel that was
    // later re-created on a standalone radio. A live leaveTag still releases it.
    final locallyManaged =
        radio is LocalTagRadio && (radio as LocalTagRadio).managesLocalTags;
    if (!locallyManaged) {
      for (final tag in exited.toList()) {
        await _guard(() async {
          final name = tagChannel(tag);
          await radio.releaseChannel(name, digestPrefix(utf8.encode(name), 16));
        });
      }
    }
    for (final tag in joined.toList()) {
      await _guard(() async {
        await _channel(tagChannel(tag));
      });
    }
    if (trusted.isNotEmpty) {
      await _guard(() async {
        await _channel(announcementsChannel);
      });
    }
    await _guard(announceActiveNodeAvatar);
    notifyListeners();
  }

  Future<void> rememberRadio(String id, String name) async {
    savedRadios[id] = name;
    await store.setString('saved-radios', jsonEncode(savedRadios));
    await store.setString('last-radio-id', id);
    lastRadioId = id;
    notifyListeners();
  }

  Future<void> forgetRadio(String id) async {
    savedRadios.remove(id);
    await store.setString('saved-radios', jsonEncode(savedRadios));
    if (lastRadioId == id) {
      lastRadioId = null;
      await store.setString('last-radio-id', '');
    }
    notifyListeners();
  }

  Future<void> toggleBulletinAlerts(bool enabled) async {
    await store.setInt('bulletin-alerts', enabled ? 1 : 0);
    alertOnBulletin = enabled;
    notifyListeners();
  }

  Future<void> setLocation(bool enabled) async {
    if (enabled) {
      throw UnsupportedError(
        'MioHere uses local map positions, not native location adverts',
      );
    }
    await radio.setAdvertLocation(false);
    await store.setStringList('location-consent', []);
  }

  Future<void> addTag(String value) async {
    final tag = normalizeTag(value);
    if (tag == null) {
      throw const FormatException(
        'Use 1–16 letters, digits or separated hyphens',
      );
    }
    if (tags.contains(tag)) return;
    tags.add(tag);
    if (selectedTags.length < 4) selectedTags.add(tag);
    await _saveTags();
  }

  Future<void> removeTag(String tag) async {
    tags.remove(tag);
    selectedTags.remove(tag);
    await _saveTags();
  }

  Future<void> editTag(String current, String value) async {
    final next = normalizeTag(value);
    if (next == null) {
      throw const FormatException(
        'Use 1–16 letters, digits or separated hyphens',
      );
    }
    if (current == next) return;
    if (tags.contains(next)) throw StateError('That tag already exists');
    tags.remove(current);
    tags.add(next);
    if (selectedTags.remove(current)) selectedTags.add(next);
    await _saveTags();
  }

  Future<void> selectTag(String tag, bool selected) async {
    if (!tags.contains(tag) || selected == selectedTags.contains(tag)) return;
    if (selected) {
      if (selectedTags.length >= 4) {
        throw StateError('Choose up to four public tags');
      }
      selectedTags.add(tag);
    } else {
      selectedTags.remove(tag);
    }
    await _saveTags();
  }

  Future<void> leaveTag(String tag) async {
    exited.add(tag);
    joined.remove(tag);
    _slots.remove(tagChannel(tag));
    await store.setStringList('exited', exited.toList());
    await store.setStringList('joined', joined.toList());
    notifyListeners();
    if (online) {
      await radio.releaseChannel(
        tagChannel(tag),
        digestPrefix(utf8.encode(tagChannel(tag)), 16),
      );
      if (discovering) await _announce(selectedTags.toList());
    }
    if (joined.isEmpty && !discovering) {
      _expiry?.cancel();
      _expiry = null;
    }
  }

  Future<void> allowTag(String tag) async {
    if (joined.contains(tag) ||
        (!tags.contains(tag) && !exited.contains(tag))) {
      return;
    }
    await _channel(discoveryChannel);
    await _channel(tagChannel(tag));
    exited.remove(tag);
    joined.add(tag);
    await store.setStringList('exited', exited.toList());
    await store.setStringList('joined', joined.toList());
    _ensureObservationTimer();
    notifyListeners();
    if (discovering) await _announce(selectedTags.toList());
  }

  Future<void> _saveTags() async {
    await store.setStringList('tags', tags.toList());
    await store.setStringList('public-tags', selectedTags.toList());
    notifyListeners();
    if (discovering) {
      if (selectedTags.isEmpty) {
        await _stopDiscovery();
        return;
      }
      await _match();
      await _announce(selectedTags.toList());
      await syncGroupMembers();
    }
  }

  Future<int> _channel(String name) async {
    final epoch = _epoch;
    final slot =
        _slots[name] ??
        await radio.channel(name, digestPrefix(utf8.encode(name), 16));
    if (epoch != _epoch) throw StateError('Radio session changed');
    return _slots[name] = slot;
  }

  Future<({String sender, int sequence})> _next() {
    final key = radio.publicKey;
    final epoch = _epoch;
    final result = _sequenceQueue.then((_) async {
      if (key == null || epoch != _epoch) {
        throw StateError('Connect a radio first');
      }
      final storageKey = 'sequence.${hex(key)}';
      final next = (await store.getInt(storageKey) ?? 0) + 1;
      uint32(next);
      await store.setInt(storageKey, next);
      if (epoch != _epoch) throw StateError('Radio session changed');
      return (sender: hex(digestPrefix(key, 8)), sequence: next);
    });
    _sequenceQueue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _announce(List<String> selection) {
    final epoch = _epoch;
    final pending = _discoveryWrites.then((_) async {
      if (epoch != _epoch) throw StateError('Radio session changed');
      final slot = await _channel(discoveryChannel);
      final identity = await _next();
      await radio.sendGroup(
        slot,
        Interest(
          identity.sender,
          identity.sequence,
          selection
              .where((tag) => joined.contains(tag) && !exited.contains(tag))
              .toList(),
        ).encode(),
      );
      await _announceHeatmap(slot, selection.isNotEmpty);
      await announceNodeIdentity(
        selection
            .where((tag) => joined.contains(tag) && !exited.contains(tag))
            .toList(),
      );
    });
    _discoveryWrites = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<void> _stopDiscovery() async {
    discovering = false;
    _refresh?.cancel();
    if (joined.isEmpty) {
      _expiry?.cancel();
      _expiry = null;
      _peers.clear();
    } else {
      _ensureObservationTimer();
    }
    notifyListeners();
    await _announce([]);
  }

  Future<void> toggleDiscovery() async {
    if (discovering) {
      await _stopDiscovery();
      return;
    }
    if (selectedTags.isEmpty) {
      throw StateError('Choose at least one public tag');
    }
    final epoch = _epoch;
    await _channel(discoveryChannel);
    if (epoch != _epoch) throw StateError('Radio session changed');
    discovering = true;
    try {
      await _match();
      if (epoch != _epoch) throw StateError('Radio session changed');
      await _announce(selectedTags.toList());
    } catch (_) {
      discovering = false;
      notifyListeners();
      rethrow;
    }
    _ensureObservationTimer();
    _repeatAnnouncement();
    notifyListeners();
    await _match();
    await syncGroupMembers();
  }

  void _ensureObservationTimer() {
    _expiry ??= Timer.periodic(
      const Duration(seconds: 10),
      (_) => notifyListeners(),
    );
  }

  void _repeatAnnouncement() {
    _refresh?.cancel();
    _refresh = Timer(nextAnnouncementDelay(), () async {
      if (!discovering) return;
      await _match();
      await _guard(() => _announce(selectedTags.toList()));
      if (discovering) _repeatAnnouncement();
    });
  }

  bool _recent(DateTime seen) {
    final elapsed = DateTime.now().difference(seen);
    return !elapsed.isNegative &&
        elapsed < Duration(seconds: recentObservationSeconds);
  }

  int recent(String tag) => _peers.values
      .where((peer) => _recent(peer.seen) && peer.data.tags.contains(tag))
      .length;

  Future<void> _match() async {
    if (!discovering) return;
    for (final tag in selectedTags.toList()) {
      if (exited.contains(tag) ||
          joined.contains(tag) ||
          _joining[tag] == _epoch) {
        continue;
      }
      final epoch = _epoch;
      _joining[tag] = epoch;
      await _guard(() async {
        final name = tagChannel(tag);
        try {
          await _channel(name);
          if (!discovering ||
              !selectedTags.contains(tag) ||
              exited.contains(tag)) {
            _slots.remove(name);
            await radio.releaseChannel(
              name,
              digestPrefix(utf8.encode(name), 16),
            );
            return;
          }
          if (joined.add(tag)) {
            await store.setStringList('joined', joined.toList());
          }
          notifyListeners();
        } finally {
          if (_joining[tag] == epoch) _joining.remove(tag);
        }
      });
      if (epoch != _epoch || !discovering) return;
    }
  }

  Future<void> sendTag(String tag, String text) async {
    if (radio is BusinessStateRadio &&
        !(radio as BusinessStateRadio).businessReady) {
      throw StateError(
        'Restore the device issuance information before using Tag channels',
      );
    }
    if (!joined.contains(tag)) {
      throw StateError('Start listening to this Tag channel first');
    }
    await announceNodeIdentity([tag]);
    final slot = await _channel(tagChannel(tag));
    final identity = await _next();
    final packet = TagChat(
      identity.sender,
      identity.sequence,
      identity.sender,
      text,
    );
    await radio.sendGroup(slot, packet.encode());
    _seen.add('${tagChannel(tag)}:${packet.sender}:${packet.sequence}');
    await _addChat(tagChannel(tag), packet.sender, packet.name, text, true);
  }

  Future<void> _addChat(
    String conversation,
    String sender,
    String name,
    String text,
    bool outgoing,
  ) async {
    (chat[conversation] ??= []).add((
      sender: sender,
      name: nodeLabel(sender),
      text: text,
      outgoing: outgoing,
      phoneTime: DateTime.now().millisecondsSinceEpoch,
    ));
    notifyListeners();
    final pending = _historyWrites.then(
      (_) => store.setString(
        'chats',
        jsonEncode({
          for (final entry in chat.entries)
            entry.key: [
              for (final item in entry.value)
                {
                  'sender': item.sender,
                  'name': item.name,
                  'text': item.text,
                  'outgoing': item.outgoing,
                  'phone_time': item.phoneTime,
                },
            ],
        }),
      ),
    );
    _historyWrites = pending.then<void>((_) {}, onError: (Object _) {});
    await pending;
  }

  Future<void> setMuted(String sender, bool mute) async {
    if (mute) {
      muted.add(sender);
    } else {
      muted.remove(sender);
    }
    await store.setStringList('muted', muted.toList());
    notifyListeners();
  }

  Future<void> _receive(GroupData frame) async {
    if (_slots[announcementsChannel] == frame.slot) {
      final epoch = _epoch;
      final saved = _announcementQueue.then((_) async {
        if (epoch != _epoch) return;
        await _receiveAnnouncement(frame.payload, epoch);
      });
      _announcementQueue = saved.then<void>((_) {}, onError: (Object _) {});
      await saved;
      return;
    }
    final packet = TagPacket.decode(frame.payload);
    if (packet == null || !await _acceptPrivatePacket(frame, packet)) return;
    if (packet is NodeIdentity && _slots[discoveryChannel] == frame.slot) {
      await receiveNodeIdentity(packet);
      return;
    }
    if (packet is HeatContribution && _slots[discoveryChannel] == frame.slot) {
      if (radio.publicKey == null ||
          packet.sender == hex(digestPrefix(radio.publicKey!, 8))) {
        return;
      }
      if (heatmap.observe(
        packet.sender,
        frame.packetId == null ? packet.sequence : ++_privateHeatSequence,
        packet.cell,
        packet.tags,
        DateTime.now(),
      )) {
        notifyListeners();
      }
      return;
    }
    if (packet is Interest && _slots[discoveryChannel] == frame.slot) {
      if (!discovering && joined.isEmpty) return;
      final key = radio.publicKey;
      if (key == null || packet.sender == hex(digestPrefix(key, 8))) return;
      final previous = _peers[packet.sender];
      if (frame.packetId == null &&
          previous != null &&
          previous.data.sequence >= packet.sequence) {
        return;
      }
      _peers.removeWhere((_, peer) => !_recent(peer.seen));
      _peers[packet.sender] = (data: packet, seen: DateTime.now());
      notifyListeners();
      await _match();
      await syncGroupMembers();
    } else if (packet is TagChat) {
      final slot = _slots.entries
          .where(
            (entry) =>
                entry.value == frame.slot &&
                entry.key.startsWith('#miohere-tag-'),
          )
          .firstOrNull;
      if (slot == null ||
          exited.contains(slot.key.substring('#miohere-tag-'.length))) {
        return;
      }
      final key = radio.publicKey;
      if (key != null && packet.sender == hex(digestPrefix(key, 8))) return;
      if (ignoredNodes.containsKey(packet.sender)) return;
      if (_seen.add(
        frame.packetId ?? '${slot.key}:${packet.sender}:${packet.sequence}',
      )) {
        final tag = slot.key.substring('#miohere-tag-'.length);
        await rememberNode(packet.sender, tag);
        await observeMember(
          tag,
          packet.sender,
          packet.name,
          DateTime.now().millisecondsSinceEpoch,
        );
        await _addChat(
          slot.key,
          packet.sender,
          packet.name,
          packet.text,
          false,
        );
        if (groupNotifications(tag).messages &&
            !muted.contains('${slot.key}:${packet.sender}')) {
          emitIncomingAlert(
            slot.key,
            '#$tag · ${nodeLabel(packet.sender)}: ${packet.text}',
          );
        }
      }
    }
  }

  Future<void> pin(Institution institution) async {
    final previous = trusted[institution.id];
    trusted[institution.id] = institution;
    if (previous != null && previous.root != institution.root) {
      followed.remove(institution.id);
    }
    await _saveTrust();
    if (online) {
      await _guard(() async {
        await _channel(announcementsChannel);
      });
    }
  }

  Future<void> subscribe(Institution institution) async {
    if (!institution.identity.validAt(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
    )) {
      throw StateError('The institution identity is expired or not yet valid');
    }
    await pin(institution);
    await follow(institution.id, true);
  }

  Future<void> unpin(String id) async {
    trusted.remove(id);
    followed.remove(id);
    await _saveTrust();
  }

  Future<void> follow(String id, bool enabled) async {
    if (enabled && !trusted.containsKey(id)) {
      throw StateError('Confirm the institution key first');
    }
    if (enabled) {
      if (!trusted[id]!.identity.validAt(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
      )) {
        throw StateError(
          'The institution identity is expired or not yet valid',
        );
      }
      if (online) await _channel(announcementsChannel);
      followed.add(id);
    } else {
      followed.remove(id);
    }
    await store.setStringList('followed', followed.toList());
    notifyListeners();
  }

  Future<void> _saveTrust() async {
    await store.setStringList('followed', followed.toList());
    await store.setString(
      'trusted',
      jsonEncode({
        'version': 1,
        'institutions': [
          for (final institution in trusted.values) institution.json,
        ],
      }),
    );
    notifyListeners();
  }

  Future<void> _receiveAnnouncement(Uint8List data, int epoch) async {
    final message = Announcement.decode(data);
    if (message == null || _bulletinSeen.contains(message.id)) return;
    final institution = await message.verify(
      trusted.values.where((entry) => followed.contains(entry.id)).toList(),
      DateTime.now(),
    );
    if (epoch != _epoch ||
        institution == null ||
        !followed.contains(institution.id) ||
        !identical(trusted[institution.id], institution)) {
      return;
    }
    final record = (
      institution: institution.id,
      root: institution.root,
      message: message,
      phoneTime: DateTime.now().millisecondsSinceEpoch,
    );
    await store.setStringList('bulletins', [
      for (final item in [record, ...bulletins])
        jsonEncode([
          item.institution,
          item.root,
          hex([...item.message.signed, ...item.message.signature]),
          item.phoneTime,
        ]),
    ]);
    _bulletinSeen.add(message.id);
    bulletins.insert(0, record);
    notifyListeners();
    if (alertOnBulletin &&
        followed.contains(institution.id) &&
        trusted[institution.id]?.root == institution.root) {
      emitIncomingAlert('feeds', 'New bulletin from ${institution.name}');
    }
  }

  Future<void> publish(String value) async {
    final data = fromHex(value.trim());
    final message = Announcement.decode(data);
    final institution = await message?.verify(
      trusted.values.toList(),
      DateTime.now(),
    );
    if (institution == null ||
        !identical(trusted[institution.id], institution)) {
      throw const FormatException(
        'The announcement needs a valid signature and publisher grant for a trusted institution',
      );
    }
    final slot = await _channel(announcementsChannel);
    if (!identical(trusted[institution.id], institution)) {
      throw StateError('Institution trust changed');
    }
    await radio.sendGroup(slot, data);
    final pending = _announcementQueue.then(
      (_) => _receiveAnnouncement(data, _epoch),
    );
    _announcementQueue = pending.then<void>((_) {}, onError: (Object _) {});
    await pending;
  }
}
