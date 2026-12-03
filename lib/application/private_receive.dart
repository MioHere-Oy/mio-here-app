part of 'miohere.dart';

extension PrivateReceive on MioHere {
  Future<void> loadPrivateReceiveState() async {
    final saved = await store.getString('private-received');
    if (saved == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in (jsonDecode(saved) as Map).entries) {
      if (entry.key is String &&
          RegExp(r'^[a-f0-9]{32}$').hasMatch(entry.key) &&
          entry.value is int &&
          now - (entry.value as int) < 300000) {
        _privateReceived[entry.key as String] = entry.value as int;
      }
    }
  }

  Future<bool> _acceptPrivatePacket(GroupData frame, TagPacket packet) {
    final work = _privateReceiveWrites.then((_) async {
      final id = frame.packetId, stamp = frame.sentAt;
      if (id == null) return true;
      if (!RegExp(r'^[a-f0-9]{32}$').hasMatch(id) || stamp == null) {
        return false;
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if ((stamp - now ~/ 1000).abs() > 120) return false;
      _privateReceived.removeWhere((_, time) => now - time >= 300000);
      if (_privateReceived.containsKey(id)) return false;
      final kind = packet.runtimeType.toString();
      final orderKey = '$kind:${packet.sender}';
      final previous = _privateOrder[orderKey];
      if (previous != null &&
          (stamp < previous.$1 ||
              (stamp == previous.$1 && packet.sequence <= previous.$2))) {
        return false;
      }
      final next = Map<String, int>.from(_privateReceived)..[id] = now;
      await store.setString('private-received', jsonEncode(next));
      _privateReceived
        ..clear()
        ..addAll(next);
      _privateOrder[orderKey] = (stamp, packet.sequence);
      return true;
    });
    _privateReceiveWrites = work.then<void>((_) {}, onError: (Object _) {});
    return work;
  }
}
