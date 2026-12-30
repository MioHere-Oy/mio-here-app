import 'dart:convert';
import 'dart:typed_data';
import 'wire.dart';

const readHandheldReport = [0xf0, 0x4d, 0x48, 1, 13];
typedef HandheldReport = ({String node, String text, int receivedAt});

HandheldReport? decodeHandheldReport(Uint8List frame) {
  if (frame.length < 6 || frame.length > 139) throw const FormatException();
  for (var i = 0; i < readHandheldReport.length; i++) {
    if (frame[i] != readHandheldReport[i]) throw const FormatException();
  }
  if (frame.length == 6 && frame[5] == 1) return null;
  if (frame[5] != 0 || frame.length < 20 || frame[18] != frame.length - 19) {
    throw const FormatException();
  }
  final seconds = ByteData.sublistView(frame).getUint32(14, Endian.little);
  final text = utf8.decode(frame.sublist(19));
  if (seconds == 0 || text.trim().isEmpty || text.contains('\x00')) {
    throw const FormatException();
  }
  return (
    node: hex(frame.sublist(6, 14)),
    text: text,
    receivedAt: seconds * 1000,
  );
}
