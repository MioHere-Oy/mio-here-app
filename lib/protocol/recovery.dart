import 'dart:convert';
import 'dart:typed_data';
import 'wire.dart';

class DeviceRecoveryRequest {
  DeviceRecoveryRequest._(this.bytes, this.hardwareUid);
  final Uint8List bytes;
  final String hardwareUid;
  factory DeviceRecoveryRequest.parse(Uint8List bytes) {
    if (bytes.length != 69 ||
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'MHRQ' ||
        bytes[4] != 1) {
      throw const FormatException('Invalid device recovery request');
    }
    final uid = ascii.decode(bytes.sublist(5, 21), allowInvalid: true);
    if (!RegExp(r'^[A-F0-9]{16}$').hasMatch(uid) ||
        !bytes.sublist(21, 37).any((b) => b != 0) ||
        !bytes.sublist(37).any((b) => b != 0)) {
      throw const FormatException('Invalid device recovery request');
    }
    return DeviceRecoveryRequest._(Uint8List.fromList(bytes), uid);
  }
  void validateBundle(Uint8List bytes) {
    if (bytes.length < 100 ||
        bytes.length > 1024 ||
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) != 'MHRB' ||
        bytes[4] != 1 ||
        hex(bytes.sublist(5, 37)) != hex(this.bytes.sublist(5, 37)) ||
        bytes.length != 99 + bytes[81] + (bytes[82] << 8)) {
      throw const FormatException(
        'The recovery response does not match this radio',
      );
    }
  }
}

Uint8List recoveryCommand(int operation, [List<int> payload = const []]) =>
    Uint8List.fromList([0xf0, 0x4d, 0x48, 1, operation, ...payload]);
Uint8List recoveryReply(Uint8List reply, int operation) {
  if (reply.length < 6 ||
      reply[0] != 0xf0 ||
      reply[1] != 0x4d ||
      reply[2] != 0x48 ||
      reply[3] != 1 ||
      reply[4] != operation ||
      reply[5] != 0) {
    throw StateError(
      'The radio could not complete device recovery. Reconnect and try again.',
    );
  }
  return reply.sublist(6);
}
