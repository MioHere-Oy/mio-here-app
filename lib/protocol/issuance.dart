import 'dart:convert';
import 'dart:typed_data';
import 'wire.dart';

enum DeviceIssuanceState { recoveryRequired, phoneTimeRequired, ready, expired }

bool isMioHereDeviceId(String value) =>
    RegExp(r'^MIOHERE-[A-Z]{2}-[0-9]{4}-[0-9]{6}$').hasMatch(value);

class DeviceIssuance {
  const DeviceIssuance(
    this.state,
    this.clockReady,
    this.hardwareUid,
    this.deviceId,
    this.scheduleId,
    this.deviceVersion,
    this.scheduleVersion,
    this.scheduleFingerprint,
  );
  final DeviceIssuanceState state;
  final bool clockReady;
  final String hardwareUid, deviceId, scheduleFingerprint;
  final int scheduleId, deviceVersion, scheduleVersion;
  bool get ready => state == DeviceIssuanceState.ready && clockReady;
  bool get recoveryRequired =>
      state == DeviceIssuanceState.recoveryRequired ||
      state == DeviceIssuanceState.expired;
  factory DeviceIssuance.parse(Uint8List reply) {
    if (reply.length != 108 ||
        reply[0] != 0xf0 ||
        reply[1] != 0x4d ||
        reply[2] != 0x48 ||
        reply[3] != 1 ||
        reply[4] != 4 ||
        reply[5] != 0) {
      throw const FormatException('Invalid device issuance status');
    }
    final p = reply.sublist(6);
    if (p[0] > 3 || p[1] > 1 || p[18] > 63) {
      throw const FormatException('Invalid device issuance fields');
    }
    final uid = ascii.decode(p.sublist(2, 18));
    if (!RegExp(r'^[A-F0-9]{16}$').hasMatch(uid)) {
      throw const FormatException('Invalid hardware identity');
    }
    final deviceId = ascii.decode(p.sublist(19, 19 + p[18]));
    if ((deviceId.isNotEmpty && !isMioHereDeviceId(deviceId)) ||
        (p[0] == 2 && deviceId.isEmpty)) {
      throw const FormatException('Invalid MioHere device identity');
    }
    return DeviceIssuance(
      DeviceIssuanceState.values[p[0]],
      p[1] == 1,
      uid,
      deviceId,
      read32(p, 82),
      read32(p, 86),
      read32(p, 90),
      hex(p.sublist(94, 102)),
    );
  }
}

Uint8List issuanceStatusCommand() =>
    Uint8List.fromList([0xf0, 0x4d, 0x48, 1, 4]);
