import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../domain/mesh.dart';
import '../platform/companion.dart';
import '../protocol/business_settings.dart';
import '../protocol/wire.dart';
import 'miohere.dart';
import 'store.dart';

/// Disposable simulation: never uses Preferences, BLE, issuer keys or servers.
class DemoSession {
  DemoSession._(this.radio, this.app);
  final DemoRadio radio;
  final MioHere app;

  static Future<DemoSession> create() async {
    final radio = DemoRadio();
    final app = MioHere(radio, DemoStore(), isDemo: true);
    await app.load();
    for (final tag in ['hiking', 'coffee', 'makers']) {
      await app.addTag(tag);
      await app.allowTag(tag);
    }
    await app.setupRadio();
    await app.rememberRadio('demo-radio', 'MioHere T9 (DEMO)');
    await app.receiveNodeIdentity(
      NodeIdentity(radio.peerId, 1, radio.peerKey, [
        'hiking',
        'coffee',
      ], avatarId: 7),
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    app.chat[tagChannel('hiking')] = [
      (
        sender: radio.peerId,
        name: nodeLabel(radio.peerId),
        text: 'Demo: hello from Helsinki! 🌿',
        outgoing: false,
        phoneTime: now,
      ),
    ];
    await app.savePrivateState();
    app.notifyGroupState();
    return DemoSession._(radio, app);
  }

  void dispose() {
    app.dispose();
    radio.close();
  }
}

class DemoStore implements LocalStore {
  final _values = <String, Object>{};
  @override
  Future<String?> getString(String key) async => _values[key] as String?;
  @override
  Future<int?> getInt(String key) async => _values[key] as int?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      (_values[key] as List<String>?)?.toList();
  @override
  Future<void> setString(String key, String value) async =>
      _values[key] = value;
  @override
  Future<void> setInt(String key, int value) async => _values[key] = value;
  @override
  Future<void> setStringList(String key, List<String> value) async =>
      _values[key] = value.toList();
}

class DemoRadio extends Companion {
  DemoRadio() {
    firmware = 'MioHere-0.11.0';
    hardware = 'MioHere T9 (DEMO)';
    batteryMillivolts = 4050;
  }
  final _messages = StreamController<GroupData>.broadcast(sync: true);
  final _directMessages = StreamController<DirectData>.broadcast(sync: true);
  final _acks = StreamController<DirectAck>.broadcast(sync: true);
  final _connections = StreamController<bool>.broadcast(sync: true);
  final _channels = <String, int>{};
  final _timers = <Timer>[];
  final peerKey = Uint8List.fromList(List.generate(32, (i) => i + 33));
  late final peerId = hex(digestPrefix(peerKey, 8));
  bool active = true;
  bool _closed = false;
  int _sequence = 10;
  int _ack = 100;
  RadioBusinessSettings _settings = RadioBusinessSettings.defaults;

  void _later(void Function() action) {
    _timers.add(
      Timer(const Duration(milliseconds: 650), () {
        if (!_closed && active) action();
      }),
    );
  }

  @override
  Uint8List? get publicKey =>
      active ? Uint8List.fromList(List.generate(32, (i) => i + 1)) : null;
  @override
  String get name => 'MioHere T9 (DEMO)';
  @override
  String? get connectedId => active ? 'demo-radio' : null;
  @override
  bool get businessReady => active;
  @override
  bool get supportsPrivateTags => true;
  @override
  bool get supportsDirect => true;
  @override
  bool get directReady => active;
  @override
  bool get supportsNodeAvatars => true;
  @override
  bool get supportsHeatmap => true;
  @override
  Stream<GroupData> get groups => _messages.stream;
  @override
  Stream<DirectData> get direct => _directMessages.stream;
  @override
  Stream<DirectAck> get directAcknowledgements => _acks.stream;
  @override
  Stream<bool> get connected => _connections.stream;
  @override
  Future<void> disconnect() async {
    active = false;
    if (!_closed) _connections.add(false);
  }

  @override
  Future<void> reconnect(String id) async {
    active = true;
    if (!_closed) _connections.add(true);
  }

  @override
  Future<void> reconnectSaved(String id) => reconnect(id);
  @override
  Future<void> pairAgain(String id) => reconnect(id);
  @override
  Future<bool> unpairRadio(String id, {required bool clearOnRadio}) async {
    await disconnect();
    return true;
  }

  @override
  Future<void> scan() async {}
  @override
  Stream<List<ScanResult>> get scans => const Stream.empty();
  @override
  Stream<bool> get scanning => Stream.value(false);
  @override
  void listenForMessages() {}
  @override
  Future<void> startBusinessReception() async {}
  @override
  void pauseReception() {}
  @override
  Future<void> resumeReception() async {}
  @override
  Future<void> readBattery() async {}
  @override
  Future<void> setAdvertLocation(bool enabled) async {}
  @override
  Future<int> channel(String name, Uint8List key) async =>
      _channels.putIfAbsent(name, () => _channels.length + 1);
  @override
  Future<void> releaseChannel(String name, Uint8List key) async {}
  @override
  Future<List<Peer>> contacts() async => [];
  @override
  Future<void> registerDirectPeer(String publicKey) async {}
  @override
  Future<int?> readOutboundRelays(String publicKey) async => 1;
  @override
  Future<RadioBusinessSettings> readBusinessSettings() async => _settings;
  @override
  Future<RadioBusinessSettings> saveBusinessSettings(
    RadioBusinessSettings value,
  ) async {
    if (!value.valid) throw const FormatException('Invalid demo settings');
    return _settings = value;
  }

  @override
  Future<void> sendGroup(int slot, Uint8List payload) async {
    if (TagPacket.decode(payload) is TagChat) {
      _later(
        () => _messages.add(
          GroupData(
            slot: slot,
            payload: TagChat(
              peerId,
              _sequence++,
              'Demo',
              'Demo reply: message received 🙂',
            ).encode(),
          ),
        ),
      );
    }
  }

  @override
  Future<DirectReceipt> transmitDirect(
    String publicKey,
    String text,
    int phoneTimestamp, {
    int attempt = 0,
  }) async {
    final ack = _ack++;
    _later(() {
      _acks.add((ack: ack, roundTripMs: 650));
      _directMessages.add((
        prefix: hex(peerKey.sublist(0, 6)),
        timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        text: 'Demo reply: private message received 🙂',
      ));
    });
    return (ack: ack, timeoutMs: 5000);
  }

  void close() {
    _closed = true;
    for (final timer in _timers) {
      timer.cancel();
    }
    unawaited(_messages.close());
    unawaited(_directMessages.close());
    unawaited(_acks.close());
    unawaited(_connections.close());
  }
}
