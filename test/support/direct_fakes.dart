import 'dart:async';
import 'dart:typed_data';
import 'package:miohere_app/application/store.dart';
import 'package:miohere_app/domain/mesh.dart';
import 'package:miohere_app/protocol/wire.dart';

class DirectTestStore implements LocalStore {
  final values = <String, Object>{};
  bool failWrites = false;
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<List<String>?> getStringList(String key) async =>
      values[key] as List<String>?;
  @override
  Future<int?> getInt(String key) async => values[key] as int?;
  @override
  Future<void> setString(String key, String value) async {
    if (failWrites) {
      throw StateError('Disk unavailable');
    }
    values[key] = value;
  }

  @override
  Future<void> setStringList(String key, List<String> value) async {
    values[key] = value;
  }

  @override
  Future<void> setInt(String key, int value) async {
    values[key] = value;
  }
}

class DirectTestRadio implements MeshRadio, DirectRadio {
  Uint8List? key = Uint8List.fromList(List.filled(32, 1));
  final peerKey = Uint8List.fromList(List.filled(32, 2));
  String get peer => hex(digestPrefix(peerKey, 8));
  final groupsController = StreamController<GroupData>.broadcast(sync: true);
  final directController = StreamController<DirectData>.broadcast(sync: true);
  final ackController = StreamController<DirectAck>.broadcast(sync: true);
  final connectionController = StreamController<bool>.broadcast(sync: true);
  final slots = <String, int>{};
  final sentGroups = <Uint8List>[];
  final sentDirect = <({String key, String text, int stamp, int attempt})>[];
  int timeoutMs = 100000, nextAck = 90;
  bool reject = false, ackEarly = false;
  Completer<DirectReceipt>? receipt;
  @override
  Uint8List? get publicKey => key;
  @override
  bool get supportsDirect => true;
  @override
  bool get directReady => key != null;
  @override
  Stream<GroupData> get groups => groupsController.stream;
  @override
  Stream<DirectData> get direct => directController.stream;
  @override
  Stream<bool> get connected => connectionController.stream;
  @override
  Stream<DirectAck> get directAcknowledgements => ackController.stream;
  @override
  Future<int> channel(String name, Uint8List key) async =>
      slots.putIfAbsent(name, () => slots.length);
  @override
  Future<void> releaseChannel(String name, Uint8List key) async {
    slots.remove(name);
  }

  @override
  Future<void> sendGroup(int slot, Uint8List payload) async {
    sentGroups.add(payload);
  }

  @override
  Future<void> registerDirectPeer(String publicKey) async {
    fromHex(publicKey, 32);
  }

  @override
  Future<List<Peer>> contacts() async => [
    (id: hex(peerKey), name: 'ignored nickname'),
  ];
  @override
  Future<void> sendDirect(String key, String message) async {
    await transmitDirect(key, message, 1);
  }

  @override
  Future<DirectReceipt> transmitDirect(
    String publicKey,
    String text,
    int phoneTimestamp, {
    int attempt = 0,
  }) async {
    if (reject) {
      throw StateError('Radio rejected message');
    }
    sentDirect.add((
      key: publicKey,
      text: text,
      stamp: phoneTimestamp,
      attempt: attempt,
    ));
    final ack = nextAck++;
    if (ackEarly) {
      ackController.add((ack: ack, roundTripMs: 12));
    }
    return receipt?.future ?? (ack: ack, timeoutMs: timeoutMs);
  }

  @override
  Future<void> setAdvertLocation(bool enabled) async {}
  @override
  Future<void> disconnect() async {
    key = null;
    connectionController.add(false);
  }

  Future<void> close() async {
    await groupsController.close();
    await directController.close();
    await ackController.close();
    await connectionController.close();
  }
}
