import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/platform/companion.dart';

final _uart = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
final _rx = Guid('6e400002-b5a3-f393-e0a9-e50e24dcca9e');
final _tx = Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e');

void main() {
  test(
    'connection writes phone time without reading the radio clock',
    () async {
      final companion = Companion(), device = _Device('00:00:00:00:00:08');
      addTearDown(() async {
        await companion.disconnect();
        await device.frames.close();
      });
      final before = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await companion.connect(device);
      expect(device.clockWrites, hasLength(1));
      expect(device.commands, [22, 1, 6]);
      expect(
        device.clockWrites.single,
        inInclusiveRange(before, DateTime.now().millisecondsSinceEpoch ~/ 1000),
      );
    },
  );

  test(
    'private messages require a live radio; ordinary public adverts stay blocked',
    () async {
      final companion = Companion();
      await expectLater(
        companion.sendDirect('01' * 32, 'ordinary private message'),
        throwsStateError,
      );
      await expectLater(companion.advertise(), throwsUnsupportedError);
      await expectLater(companion.contacts(), throwsStateError);
    },
  );
  test(
    'OTA refuses firmware without DFU before disconnecting Companion',
    () async {
      final companion = Companion();
      final device = _Device('00:00:00:00:00:03');
      addTearDown(() async {
        await companion.disconnect();
        await device.frames.close();
      });
      await companion.connect(device);
      await expectLater(companion.prepareFirmwareUpdate(), throwsStateError);
      expect(companion.connectedId, device.remoteId.str);
    },
  );

  test(
    'OTA releases Companion only after discovering protected DFU service',
    () async {
      final companion = Companion();
      final device = _Device('00:00:00:00:00:04')..dfu = true;
      addTearDown(() async {
        await companion.disconnect();
        await device.frames.close();
      });
      await companion.connect(device);
      await companion.prepareFirmwareUpdate();
      expect(companion.connectedId, isNull);
      expect(companion.publicKey, isNull);
      expect(device.commands, [22, 1, 6]);
    },
  );

  test(
    'a pending slot scan cannot continue on the replacement radio',
    () async {
      final companion = Companion();
      final first = _Device('00:00:00:00:00:01');
      final second = _Device('00:00:00:00:00:02');
      addTearDown(() async {
        await companion.disconnect();
        await first.frames.close();
        await second.frames.close();
      });
      await companion.connect(first);

      final writing = Completer<void>();
      final release = Completer<void>();
      first.onSlotRead = () async {
        writing.complete();
        await release.future;
      };
      final configuring = companion.channel('outdoor', Uint8List(16));
      final failed = expectLater(
        configuring,
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Radio session changed',
          ),
        ),
      );
      await writing.future;

      final switching = companion.connect(second);
      await second.subscribed.future;
      release.complete();
      await failed;
      await switching;
      expect(second.commands, [22, 1, 6]);
      expect(companion.connectedId, second.remoteId.str);
    },
  );
}

class _Device extends BluetoothDevice {
  _Device(String id) : super(remoteId: DeviceIdentifier(id));

  final frames = StreamController<List<int>>.broadcast(sync: true);
  final subscribed = Completer<void>();
  final commands = <int>[];
  final clockWrites = <int>[];
  bool dfu = false;
  Future<void> Function()? onSlotRead;

  @override
  int get mtuNow => 247;

  @override
  Future<void> connect({
    Duration timeout = const Duration(seconds: 35),
    int? mtu = 512,
    bool autoConnect = false,
  }) async {}

  @override
  Future<void> disconnect({
    int timeout = 35,
    bool queue = true,
    int androidDelay = 2000,
  }) async {}

  @override
  Stream<BluetoothConnectionState> get connectionState => const Stream.empty();

  @override
  Future<List<BluetoothService>> discoverServices({
    bool subscribeToServicesChanged = true,
    int timeout = 15,
  }) async => [
    _Service(this),
    if (dfu) _Service(this, Guid('00001530-1212-efde-1523-785feabcd123')),
  ];

  Future<void> send(List<int> data) async {
    final command = data[0];
    if (command == 6) {
      clockWrites.add(
        ByteData.sublistView(
          Uint8List.fromList(data),
        ).getUint32(1, Endian.little),
      );
    }
    commands.add(command);
    final response = switch (command) {
      22 => [13, 14, 10, 2],
      1 => [5, ...List.filled(57, 0)],
      5 => [9, 255, 255, 255, 255],
      6 => [0],
      31 => [1, 2],
      32 => [0],
      _ => throw StateError('Unexpected command $command'),
    };
    frames.add(response);
    if (command == 31) await onSlotRead?.call();
  }
}

class _Service implements BluetoothService {
  _Service(_Device device, [Guid? serviceUuid])
    : uuid = serviceUuid ?? _uart,
      characteristics = [
        _Characteristic(device, _rx),
        _Characteristic(device, _tx),
      ];

  @override
  final Guid uuid;
  @override
  final List<BluetoothCharacteristic> characteristics;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Characteristic extends BluetoothCharacteristic {
  _Characteristic(this.device, Guid uuid)
    : super(
        remoteId: device.remoteId,
        serviceUuid: _uart,
        characteristicUuid: uuid,
      );

  @override
  final _Device device;
  @override
  Stream<List<int>> get onValueReceived => device.frames.stream;
  @override
  CharacteristicProperties get properties =>
      const CharacteristicProperties(write: true, notify: true);

  @override
  Future<bool> setNotifyValue(
    bool notify, {
    int timeout = 15,
    bool forceIndications = false,
  }) async {
    device.subscribed.complete();
    return true;
  }

  @override
  Future<void> write(
    List<int> value, {
    bool withoutResponse = false,
    bool allowLongWrite = false,
    int timeout = 15,
  }) => device.send(value);
}
