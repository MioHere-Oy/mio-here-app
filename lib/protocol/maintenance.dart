import 'dart:typed_data';

const _prefix = [0xf0, 0x4d, 0x48, 1];
Uint8List unpairCommand() => Uint8List.fromList([..._prefix, 2, 0xa5]);
void verifyUnpairReply(Uint8List frame) {
  if (frame.length != 6 ||
      frame[0] != _prefix[0] ||
      frame[1] != _prefix[1] ||
      frame[2] != _prefix[2] ||
      frame[3] != 1 ||
      frame[4] != 2) {
    throw const FormatException('Invalid radio unpair acknowledgement');
  }
  if (frame[5] != 0) {
    throw StateError(
      'The radio could not clear its Bluetooth binding. Your phone binding was kept.',
    );
  }
}

bool supportsEventReception(String firmware) {
  final match = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(firmware);
  if (match == null) return false;
  final major = int.parse(match[1]!);
  final minor = int.parse(match[2]!);
  final patch = int.parse(match[3]!);
  return major > 0 || minor > 11 || (minor == 11 && patch >= 1);
}

Uint8List foregroundCommand(bool active, {bool eventDriven = false}) =>
    Uint8List.fromList([..._prefix, 3, active ? (eventDriven ? 2 : 1) : 0]);
void verifyForegroundReply(Uint8List frame) {
  if (frame.length != 6 ||
      frame[0] != 0xf0 ||
      frame[1] != 0x4d ||
      frame[2] != 0x48 ||
      frame[3] != 1 ||
      frame[4] != 3 ||
      frame[5] != 0) {
    throw StateError('Radio disconnected while refreshing the session');
  }
}
