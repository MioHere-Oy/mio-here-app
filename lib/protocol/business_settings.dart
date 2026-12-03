import 'dart:typed_data';

class RadioBusinessSettings {
  const RadioBusinessSettings({
    this.floodMaxHops = 64,
    this.pathHashBytes = 1,
    this.rxDelayMilli = 0,
    this.floodTxDelayMilli = 500,
    this.directTxDelayMilli = 200,
  });
  final int floodMaxHops,
      pathHashBytes,
      rxDelayMilli,
      floodTxDelayMilli,
      directTxDelayMilli;
  static const defaults = RadioBusinessSettings();
  bool get valid =>
      floodMaxHops >= 1 &&
      floodMaxHops <= 64 &&
      pathHashBytes >= 1 &&
      pathHashBytes <= 3 &&
      rxDelayMilli >= 0 &&
      rxDelayMilli <= 20000 &&
      floodTxDelayMilli >= 0 &&
      floodTxDelayMilli <= 2000 &&
      directTxDelayMilli >= 0 &&
      directTxDelayMilli <= 2000;
  Uint8List encode() {
    if (!valid) {
      throw const FormatException(
        'Choose business routing values within the allowed ranges',
      );
    }
    final bytes = Uint8List(9)
      ..[0] = 1
      ..[1] = floodMaxHops
      ..[2] = pathHashBytes;
    ByteData.sublistView(bytes)
      ..setUint16(3, rxDelayMilli, Endian.little)
      ..setUint16(5, floodTxDelayMilli, Endian.little)
      ..setUint16(7, directTxDelayMilli, Endian.little);
    return bytes;
  }

  factory RadioBusinessSettings.reply(Uint8List frame, int operation) {
    if (frame.length < 6 ||
        frame[0] != 0xf0 ||
        frame[1] != 0x4d ||
        frame[2] != 0x48 ||
        frame[3] != 1 ||
        frame[4] != operation) {
      throw const FormatException('Invalid business settings reply');
    }
    if (frame[5] != 0) {
      throw StateError(
        'The radio could not save or confirm these business settings. Reconnect and try again.',
      );
    }
    if (frame.length != 15 || frame[6] != 1) {
      throw const FormatException('Invalid business settings reply');
    }
    final d = ByteData.sublistView(frame);
    final value = RadioBusinessSettings(
      floodMaxHops: frame[7],
      pathHashBytes: frame[8],
      rxDelayMilli: d.getUint16(9, Endian.little),
      floodTxDelayMilli: d.getUint16(11, Endian.little),
      directTxDelayMilli: d.getUint16(13, Endian.little),
    );
    if (!value.valid) {
      throw const FormatException('Invalid business settings reply');
    }
    return value;
  }
  @override
  bool operator ==(Object other) =>
      other is RadioBusinessSettings &&
      other.floodMaxHops == floodMaxHops &&
      other.pathHashBytes == pathHashBytes &&
      other.rxDelayMilli == rxDelayMilli &&
      other.floodTxDelayMilli == floodTxDelayMilli &&
      other.directTxDelayMilli == directTxDelayMilli;
  @override
  int get hashCode => Object.hash(
    floodMaxHops,
    pathHashBytes,
    rxDelayMilli,
    floodTxDelayMilli,
    directTxDelayMilli,
  );
}

class RadioDiagnostics {
  const RadioDiagnostics({
    required this.uptimeSeconds,
    required this.queueLength,
    required this.errorFlags,
    required this.noiseFloor,
    required this.lastRssi,
    required this.lastSnr,
    required this.txAirSeconds,
    required this.rxAirSeconds,
    required this.received,
    required this.sent,
    required this.floodSent,
    required this.directSent,
    required this.floodReceived,
    required this.directReceived,
    required this.receiveErrors,
  });
  final int uptimeSeconds,
      queueLength,
      errorFlags,
      noiseFloor,
      lastRssi,
      txAirSeconds,
      rxAirSeconds,
      received,
      sent,
      floodSent,
      directSent,
      floodReceived,
      directReceived,
      receiveErrors;
  final double lastSnr;
  factory RadioDiagnostics.parse(
    Uint8List core,
    Uint8List radio,
    Uint8List packets,
  ) {
    if (core.length != 11 ||
        radio.length != 14 ||
        packets.length != 30 ||
        core[0] != 24 ||
        core[1] != 0 ||
        radio[0] != 24 ||
        radio[1] != 1 ||
        packets[0] != 24 ||
        packets[1] != 2) {
      throw const FormatException('Invalid radio diagnostic reply');
    }
    final a = ByteData.sublistView(core),
        b = ByteData.sublistView(radio),
        c = ByteData.sublistView(packets);
    return RadioDiagnostics(
      uptimeSeconds: a.getUint32(4, Endian.little),
      queueLength: core[10],
      errorFlags: a.getUint16(8, Endian.little),
      noiseFloor: b.getInt16(2, Endian.little),
      lastRssi: b.getInt8(4),
      lastSnr: b.getInt8(5) / 4,
      txAirSeconds: b.getUint32(6, Endian.little),
      rxAirSeconds: b.getUint32(10, Endian.little),
      received: c.getUint32(2, Endian.little),
      sent: c.getUint32(6, Endian.little),
      floodSent: c.getUint32(10, Endian.little),
      directSent: c.getUint32(14, Endian.little),
      floodReceived: c.getUint32(18, Endian.little),
      directReceived: c.getUint32(22, Endian.little),
      receiveErrors: c.getUint32(26, Endian.little),
    );
  }
}
