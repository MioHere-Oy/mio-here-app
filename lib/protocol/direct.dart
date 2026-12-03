import 'dart:convert';
import 'dart:typed_data';
import '../domain/mesh.dart';
import 'wire.dart';

Uint8List directTextCommand(
  String publicKey,
  String text,
  int phoneTimestamp, {
  int attempt = 0,
}) {
  final key = fromHex(publicKey, 32), body = utf8.encode(text);
  if (body.isEmpty ||
      body.length > 160 ||
      text.contains('\u0000') ||
      attempt < 0 ||
      attempt > 255) {
    throw const FormatException(
      'Use 1–160 UTF-8 bytes without null characters',
    );
  }
  if (attempt > 3 && body.length > 158) {
    throw const FormatException(
      "This message is too long to retry again. Send a shorter message.",
    );
  }
  return Uint8List.fromList([
    2,
    0,
    attempt,
    ...uint32(phoneTimestamp),
    ...key.take(6),
    ...body,
  ]);
}

DirectReceipt decodeDirectReceipt(Uint8List frame) {
  if (frame.length != 10 || frame[0] != 6 || frame[1] > 1) {
    throw const FormatException('Invalid private message send response');
  }
  final timeout = read32(frame, 6);
  if (read32(frame, 2) == 0 || timeout == 0 || timeout > 300000) {
    throw const FormatException(
      'The radio did not provide a delivery confirmation window',
    );
  }
  return (ack: read32(frame, 2), timeoutMs: timeout);
}

DirectAck? decodeDirectAck(Uint8List frame) =>
    frame.length == 9 && frame[0] == 0x82
    ? (ack: read32(frame, 1), roundTripMs: read32(frame, 5))
    : null;

DirectData? decodeDirectMessage(Uint8List frame) {
  final offset = frame.isNotEmpty && frame[0] == 16 ? 4 : 1;
  if (frame.isEmpty ||
      (frame[0] != 7 && frame[0] != 16) ||
      frame.length <= offset + 12 ||
      frame[offset + 7] != 0) {
    return null;
  }
  String text;
  try {
    text = utf8.decode(frame.sublist(offset + 12));
  } on FormatException {
    return null;
  }
  if (text.isEmpty ||
      text.contains('\u0000') ||
      utf8.encode(text).length > 160) {
    return null;
  }
  return (
    prefix: hex(frame.sublist(offset, offset + 6)),
    timestamp: read32(frame, offset + 8),
    text: text,
  );
}
