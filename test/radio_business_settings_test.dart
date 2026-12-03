import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:miohere_app/protocol/business_settings.dart';

Uint8List reply(List<int> payload, {int op = 10, int status = 0}) =>
    Uint8List.fromList([0xf0, 0x4d, 0x48, 1, op, status, ...payload]);

void main() {
  test(
    'routing settings use the bounded device record and require confirmation',
    () {
      const defaults = RadioBusinessSettings.defaults;
      expect(defaults.encode(), [1, 64, 1, 0, 0, 0xf4, 1, 0xc8, 0]);
      expect(
        RadioBusinessSettings.reply(reply(defaults.encode()), 10),
        defaults,
      );
      const custom = RadioBusinessSettings(
        floodMaxHops: 8,
        pathHashBytes: 3,
        rxDelayMilli: 20000,
        floodTxDelayMilli: 2000,
        directTxDelayMilli: 0,
      );
      expect(
        RadioBusinessSettings.reply(reply(custom.encode(), op: 11), 11),
        custom,
      );
      expect(
        () => RadioBusinessSettings.reply(reply(custom.encode(), op: 11), 10),
        throwsFormatException,
      );
      expect(
        () => RadioBusinessSettings.reply(reply([], status: 3), 10),
        throwsStateError,
      );
      for (final bad in [
        const RadioBusinessSettings(floodMaxHops: 0),
        const RadioBusinessSettings(floodMaxHops: 65),
        const RadioBusinessSettings(pathHashBytes: 4),
        const RadioBusinessSettings(rxDelayMilli: 20001),
        const RadioBusinessSettings(floodTxDelayMilli: 2001),
        const RadioBusinessSettings(directTxDelayMilli: -1),
      ]) {
        expect(() => bad.encode(), throwsFormatException);
      }
      expect(
        () => RadioBusinessSettings.reply(reply([1, 64, 1]), 10),
        throwsFormatException,
      );
      expect(
        () => RadioBusinessSettings.reply(
          reply([2, 64, 1, 0, 0, 0, 0, 0, 0]),
          10,
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'native MeshCore statistics preserve unsigned counters and signed radio units',
    () {
      final core = Uint8List(11)
        ..[0] = 24
        ..[1] = 0
        ..[10] = 3;
      ByteData.sublistView(core)
        ..setUint16(2, 4100, Endian.little)
        ..setUint32(4, 86401, Endian.little);
      final radio = Uint8List(14)
        ..[0] = 24
        ..[1] = 1;
      ByteData.sublistView(radio)
        ..setInt16(2, -115, Endian.little)
        ..setInt8(4, -103)
        ..setInt8(5, -11)
        ..setUint32(6, 13, Endian.little)
        ..setUint32(10, 29, Endian.little);
      final packets = Uint8List(30)
        ..[0] = 24
        ..[1] = 2;
      for (var i = 0; i < 7; i++) {
        ByteData.sublistView(
          packets,
        ).setUint32(2 + i * 4, 0xf1234567 + i, Endian.little);
      }
      final d = RadioDiagnostics.parse(core, radio, packets);
      expect(d.uptimeSeconds, 86401);
      expect(d.queueLength, 3);
      expect(d.noiseFloor, -115);
      expect(d.lastRssi, -103);
      expect(d.lastSnr, -2.75);
      expect(d.txAirSeconds, 13);
      expect(d.rxAirSeconds, 29);
      expect(d.received, 0xf1234567);
      expect(d.receiveErrors, 0xf123456d);
      expect(
        () => RadioDiagnostics.parse(core.sublist(0, 10), radio, packets),
        throwsFormatException,
      );
      radio[1] = 2;
      expect(
        () => RadioDiagnostics.parse(core, radio, packets),
        throwsFormatException,
      );
    },
  );
  test(
    'device setting capability is separate from protected Tag capability',
    () {
      final radio = Companion()..firmware = 'MioHere-0.8.1';
      expect(radio.supportsPrivateTags, isTrue);
      expect(radio.supportsBusinessSettings, isFalse);
      radio.firmware = 'MioHere-0.9.0';
      expect(radio.supportsBusinessSettings, isTrue);
    },
  );
}
