import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/protocol/business_frame.dart';
import 'package:miohere_app/protocol/issuance.dart';
import 'package:miohere_app/protocol/wire.dart';

void main() {
  test(
    'private BLE metadata is required and parsed without exposing air keys',
    () {
      final payload = Interest('11' * 8, 1, ['hiking']).encode();
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final frame = Uint8List.fromList([
        27,
        0,
        0x4d,
        0x32,
        4,
        0,
        255,
        255,
        payload.length,
        ...payload,
        ...List.filled(16, 0xab),
        ...uint32(now),
      ]);
      final decoded = decodeBusinessFrame(frame);
      expect(decoded.slot, 4);
      expect(decoded.packetId, 'ab' * 16);
      expect(decoded.sentAt, now);
      expect((TagPacket.decode(decoded.payload) as Interest).tags, ['hiking']);
      expect(
        () => decodeBusinessFrame(frame.sublist(0, frame.length - 1)),
        throwsFormatException,
      );
      final old = Uint8List.fromList([
        27,
        0,
        0,
        0,
        4,
        0,
        255,
        255,
        payload.length,
        ...payload,
      ]);
      expect(() => decodeBusinessFrame(old), throwsFormatException);
    },
  );
  test('issuance status distinguishes missing, time required and ready', () {
    final reply = Uint8List(108);
    reply.setRange(0, 6, [0xf0, 0x4d, 0x48, 1, 4, 0]);
    final p = ByteData.sublistView(reply, 6);
    reply.setRange(8, 24, ascii.encode('0011223344556677'));
    expect(DeviceIssuance.parse(reply).recoveryRequired, isTrue);
    reply[6] = 1;
    expect(DeviceIssuance.parse(reply).ready, isFalse);
    expect(DeviceIssuance.parse(reply).recoveryRequired, isFalse);
    reply[6] = 2;
    reply[7] = 1;
    final name = ascii.encode('MIOHERE-FI-2612-000001');
    reply[24] = name.length;
    reply.setRange(25, 25 + name.length, name);
    p.setUint32(82, 1, Endian.little);
    expect(DeviceIssuance.parse(reply).ready, isTrue);
    expect(DeviceIssuance.parse(reply).deviceId, 'MIOHERE-FI-2612-000001');
    expect(DeviceIssuance.parse(reply).scheduleId, 1);
    reply[6] = 9;
    expect(() => DeviceIssuance.parse(reply), throwsFormatException);
  });
}
