import 'dart:typed_data';
import '../domain/mesh.dart';
import 'wire.dart';

GroupData decodeBusinessFrame(Uint8List frame) {
  if (frame.length < 9 ||
      frame[0] != 27 ||
      frame[6] != 255 ||
      frame[7] != 255 ||
      frame.length < 9 + frame[8]) {
    throw const FormatException('Invalid business frame');
  }
  final end = 9 + frame[8];
  final payload = frame.sublist(9, end);
  if (frame[2] == 0x4d && frame[3] == 0x32) {
    if (frame.length != end + 20 || TagPacket.decode(payload) == null) {
      throw const FormatException('Invalid private message metadata');
    }
    return GroupData(
      slot: frame[4],
      payload: payload,
      packetId: hex(frame.sublist(end, end + 16)),
      sentAt: read32(frame, end + 16),
    );
  }
  if (frame[2] != 0 ||
      frame[3] != 0 ||
      frame.length != end ||
      !(payload.length >= 4 &&
          payload[0] == 0x49 &&
          payload[1] == 0x48 &&
          payload[2] == 1 &&
          payload[3] == 3)) {
    throw const FormatException('Unprotected Tag message rejected');
  }
  return GroupData(slot: frame[4], payload: payload);
}
