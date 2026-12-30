import 'dart:typed_data';

String? normalizeTag(String value) {
  final result = value.trim().toLowerCase();
  return isTag(result) ? result : null;
}

bool isTag(String value) =>
    value.length <= 16 && RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(value);

const discoveryChannel = '#miohere-discovery';
const announcementsChannel = '#miohere-announcements';
String tagChannel(String slug) => '#miohere-tag-$slug';

String nodeLabel(String id) => id == 'self' ? 'Local radio' : 'Node $id';
// Display abbreviations only. Routing, verification and ignore lists use full IDs.
String shortNodeId(String id) =>
    (id.length > 4 ? id.substring(0, 4) : id).toUpperCase();
String abbreviatedNodeId(String id) =>
    (id.length > 8
            ? '${id.substring(0, 4)}…${id.substring(id.length - 4)}'
            : id)
        .toUpperCase();

abstract interface class BusinessStateRadio {
  bool get businessReady;
  Stream<void> get businessStateChanges;
}

typedef Peer = ({String id, String name});

class GroupData {
  const GroupData({
    required this.slot,
    required this.payload,
    this.packetId,
    this.sentAt,
  });
  final int slot;
  final Uint8List payload;
  final String? packetId;
  final int? sentAt;
}

typedef DirectData = ({String prefix, int timestamp, String text});

typedef DirectReceipt = ({int ack, int timeoutMs});
typedef DirectAck = ({int ack, int roundTripMs});

abstract interface class DirectRadio {
  bool get supportsDirect;
  bool get directReady;
  Stream<DirectAck> get directAcknowledgements;
  Future<void> registerDirectPeer(String publicKey);
  Future<DirectReceipt> transmitDirect(
    String publicKey,
    String text,
    int phoneTimestamp, {
    int attempt = 0,
  });
}

abstract interface class NodeRouteRadio {
  Future<int?> readOutboundRelays(String publicKey);
}

abstract interface class NodeAvatarRadio {
  bool get supportsNodeAvatars;
}

/// A radio with its own editor can rejoin a channel while disconnected.
abstract interface class LocalTagRadio {
  bool get managesLocalTags;
}

abstract interface class MeshRadio {
  Uint8List? get publicKey;
  Stream<GroupData> get groups;
  Stream<DirectData> get direct;
  Stream<bool> get connected;
  Future<void> disconnect();
  Future<int> channel(String name, Uint8List key);
  Future<void> releaseChannel(String name, Uint8List key);
  Future<void> sendGroup(int slot, Uint8List payload);
  Future<List<Peer>> contacts();
  Future<void> sendDirect(String key, String message);
  Future<void> setAdvertLocation(bool enabled);
}

abstract interface class HeatmapRadio {
  bool get supportsHeatmap;
}
