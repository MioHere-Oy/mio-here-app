import 'radio_lifecycle.dart';
import '../protocol/handheld_feed.dart';
import '../protocol/handheld_map.dart';
import '../protocol/handheld_report.dart';
import '../protocol/institutions.dart';
import 'restart_completion.dart';
import 'background_radio_session.dart';
import '../domain/battery.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../domain/mesh.dart';
import '../application/firmware_update.dart';
import '../protocol/wire.dart';
import '../protocol/maintenance.dart';
import '../protocol/business_frame.dart';
import '../protocol/issuance.dart';
import '../protocol/business_settings.dart';
import '../protocol/recovery.dart';
import '../protocol/direct.dart';
import '../protocol/node_route.dart';
import 'package:cryptography/cryptography.dart';

// Nordic UART UUIDs and Companion frame layouts adapted from MeshCore Open.
// See third_party/meshcore-open-LICENSE.
final _service = Guid('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
final _rx = Guid('6e400002-b5a3-f393-e0a9-e50e24dcca9e');
final _tx = Guid('6e400003-b5a3-f393-e0a9-e50e24dcca9e');

typedef LoRaSettings = ({
  int frequencyKHz,
  int bandwidthHz,
  int spreadingFactor,
  int codingRate,
  int txPowerDbm,
});

LoRaSettings? decodeLoRaSettings(Uint8List selfInfo) {
  if (selfInfo.length < 58 || selfInfo[0] != 5) return null;
  final data = ByteData.sublistView(selfInfo);
  return (
    frequencyKHz: data.getUint32(48, Endian.little),
    bandwidthHz: data.getUint32(52, Endian.little),
    spreadingFactor: selfInfo[56],
    codingRate: selfInfo[57],
    txPowerDbm: data.getInt8(2),
  );
}

String _cstring(List<int> data) => utf8.decode(
  data.takeWhile((byte) => byte != 0).toList(),
  allowMalformed: true,
);

class _Rejected implements Exception {
  const _Rejected(this.code);
  final int code;
  @override
  String toString() => 'Radio rejected the command (error $code)';
}

class Companion
    implements
        MeshRadio,
        FirmwareRadio,
        HeatmapRadio,
        ForegroundRadio,
        DirectRadio,
        NodeRouteRadio,
        BusinessStateRadio,
        LocalTagRadio,
        NodeAvatarRadio {
  @override
  bool get managesLocalTags => hardware == 'MioHere T9 Keyboard';
  final _businessStates = StreamController<void>.broadcast();
  @override
  Stream<void> get businessStateChanges => _businessStates.stream;
  @override
  bool get supportsNodeAvatars {
    final version = RegExp(
      r'^MioHere-(\d+)\.(\d+)\.(\d+)$',
    ).firstMatch(firmware);
    return version != null &&
        (int.parse(version[1]!) > 0 || int.parse(version[2]!) >= 11);
  }

  @override
  bool get supportsDirect {
    final m = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(firmware);
    return m != null && (int.parse(m[1]!) > 0 || int.parse(m[2]!) >= 10);
  }

  @override
  bool get directReady => supportsDirect && businessReady;

  final _directAcks = StreamController<DirectAck>.broadcast();
  final _directIntroductions = <String>{};
  @override
  Stream<DirectAck> get directAcknowledgements => _directAcks.stream;
  @override
  bool connecting = false;
  @override
  bool get backgroundReception => _backgroundReception;
  bool _backgroundReception = false;
  bool get _eventReception =>
      Platform.isIOS && supportsEventReception(firmware);
  Future<bool> _startBackgroundReception() async =>
      _eventReception || await BackgroundRadioSession.start();
  bool _foreground = true;
  bool _wantReceive = false;
  int _foregroundEpoch = 0;
  int _restartEpoch = -1;
  Future<void>? _restartWork;
  Timer? _heartbeat;
  int _lastClockSync = 0;
  bool _heartbeatBusy = false;
  bool get _supportsForegroundLease {
    final m = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(firmware);
    if (m == null) return false;
    final major = int.parse(m[1]!),
        minor = int.parse(m[2]!),
        patch = int.parse(m[3]!);
    return major > 0 || minor > 5 || (minor == 5 && patch >= 10);
  }

  bool get supportsPrivateTags {
    final match = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(firmware);
    return match != null &&
        (int.parse(match[1]!) > 0 ||
            int.parse(match[2]!) > 8 ||
            (int.parse(match[2]!) == 8 && int.parse(match[3]!) >= 1));
  }

  DeviceIssuance? _issuance;
  DeviceIssuance? get issuance => _issuance;
  @override
  bool get businessReady => supportsPrivateTags && (_issuance?.ready ?? false);
  bool get supportsBusinessSettings {
    final m = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(firmware);
    return m != null && (int.parse(m[1]!) > 0 || int.parse(m[2]!) >= 9);
  }

  bool get supportsHandheldMap => managesLocalTags && businessReady;
  Future<void> copyMapSheet(Future<Uint8List?> Function() prepare) async {
    final session = _generation;
    void check() {
      if (!supportsHandheldMap || session != _generation) {
        throw StateError('Radio session changed');
      }
    }

    check();
    final data = await prepare();
    if (data == null) return;
    check();
    var next = 0;
    for (final chunk in mapChunks(data)) {
      await _serial(() async {
        check();
        final reply = await _request(chunk, {0xf0});
        check();
        next += chunk.length - 8;
        if (!mapAcknowledged(reply, next)) {
          throw StateError('Map transfer failed');
        }
      });
    }
  }

  Future<HandheldReport?> readSelectedReport() {
    final session = _generation;
    void check() {
      if (!supportsHandheldReports || session != _generation) {
        throw StateError('Radio session changed');
      }
    }

    return _serial(() async {
      check();
      final reply = await _request(readHandheldReport, {0xf0});
      check();
      return decodeHandheldReport(reply);
    });
  }

  bool get supportsHandheldReports => managesLocalTags && businessReady;

  bool get supportsHandheldFeeds => managesLocalTags && businessReady;

  Future<void> copyPublisher(
    Institution institution,
    PublisherGrant grant,
  ) async {
    final generation = _generation;
    if (!supportsHandheldFeeds) {
      throw StateError(
        'Connect an authorized radio before changing business settings',
      );
    }
    final command = await handheldFeedCommand(
      institution,
      grant,
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    if (generation != _generation || !supportsHandheldFeeds) {
      throw StateError('Radio session changed');
    }
    await _serial(() async {
      if (!supportsHandheldFeeds || generation != _generation) {
        throw StateError('Radio session changed');
      }
      final reply = await _request(command, {0xf0});
      if (!handheldFeedSaved(reply)) {
        throw StateError(
          'Check the radio’s subscription slots, key and clock, then retry.',
        );
      }
    });
  }

  Future<RadioBusinessSettings> readBusinessSettings() => _serial(() async {
    if (!supportsBusinessSettings) {
      throw StateError(
        'Update the radio firmware to configure mesh forwarding',
      );
    }
    return RadioBusinessSettings.reply(
      await _request([0xf0, 0x4d, 0x48, 1, 10], {0xf0}),
      10,
    );
  });
  Future<RadioBusinessSettings> saveBusinessSettings(
    RadioBusinessSettings value,
  ) => _serial(() async {
    if (!supportsBusinessSettings || !businessReady) {
      throw StateError(
        'Connect an authorized radio before changing business settings',
      );
    }
    final saved = RadioBusinessSettings.reply(
      await _request([0xf0, 0x4d, 0x48, 1, 11, ...value.encode()], {0xf0}),
      11,
    );
    final checked = RadioBusinessSettings.reply(
      await _request([0xf0, 0x4d, 0x48, 1, 10], {0xf0}),
      10,
    );
    if (saved != value || checked != value) {
      throw StateError(
        'The radio could not save or confirm these business settings. Reconnect and try again.',
      );
    }
    return checked;
  });
  Future<RadioDiagnostics> readDiagnostics() => _serial(
    () async => RadioDiagnostics.parse(
      await _request([56, 0], {24}),
      await _request([56, 1], {24}),
      await _request([56, 2], {24}),
    ),
  );
  Future<void> restartRadio() => _serial(() async {
    final device = _device!;
    final ended = Completer<void>();
    final subscription = device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected &&
          !ended.isCompleted) {
        ended.complete();
      }
    });
    try {
      await awaitRestartDisconnect(
        send: () => _write!.write([
          19,
          ...ascii.encode('reboot'),
        ], withoutResponse: false),
        disconnected: ended.future,
      );
    } finally {
      await subscription.cancel();
    }
  });
  Future<void> synchronizePhoneTime() => _serial(() async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _request([6, ...uint32(now)], {0});
    _lastClockSync = now;
  });

  Future<DeviceIssuance> refreshIssuance() => _serial(() async {
    if (!supportsPrivateTags) {
      throw StateError('Update the radio firmware to protect Tag privacy');
    }
    final status = DeviceIssuance.parse(
      await _request(issuanceStatusCommand(), {0xf0}),
    );
    _issuance = status;
    _businessStates.add(null);
    return status;
  });
  Future<Uint8List> enrollRecovery(
    Uint8List publicKey,
    Uint8List credentialId,
  ) => _serial(() async {
    if (!businessReady || publicKey.length != 32 || credentialId.length != 16) {
      throw StateError(
        'The device must have valid issuance information to save a recovery credential',
      );
    }
    final reply = await _request(
      [0xf0, 0x4d, 0x48, 1, 8, ...publicKey, ...credentialId],
      {0xf0},
    );
    if (reply.length < 6 ||
        reply[0] != 0xf0 ||
        reply[1] != 0x4d ||
        reply[2] != 0x48 ||
        reply[3] != 1 ||
        reply[4] != 8 ||
        reply[5] != 0) {
      throw StateError('The radio could not create a recovery credential');
    }
    return reply.sublist(6);
  });

  Future<DeviceRecoveryRequest> requestDeviceRecovery() => _serial(() async {
    if (!supportsPrivateTags) {
      throw StateError(
        'Update the radio firmware to restore device issuance information',
      );
    }
    final request = DeviceRecoveryRequest.parse(
      recoveryReply(await _request(recoveryCommand(5), {0xf0}), 5),
    );
    if (request.hardwareUid != _issuance?.hardwareUid) {
      throw StateError('The recovery response does not match this radio');
    }
    return request;
  });

  Future<DeviceIssuance> restoreDeviceIssuance(
    DeviceRecoveryRequest request,
    Uint8List bundle,
  ) => _serial(() async {
    request.validateBundle(bundle);
    if (request.hardwareUid != _issuance?.hardwareUid) {
      throw StateError('The recovery response does not match this radio');
    }
    final digest = (await Sha256().hash(bundle)).bytes;
    recoveryReply(
      await _request(
        recoveryCommand(6, [
          bundle.length & 255,
          bundle.length >> 8,
          ...digest,
        ]),
        {0xf0},
      ),
      6,
    );
    for (var offset = 0; offset < bundle.length; offset += 180) {
      final end = (offset + 180).clamp(0, bundle.length);
      recoveryReply(
        await _request(
          recoveryCommand(7, [
            offset & 255,
            offset >> 8,
            ...bundle.sublist(offset, end),
          ]),
          {0xf0},
        ),
        7,
      );
    }
    await _request(
      [6, ...uint32(DateTime.now().millisecondsSinceEpoch ~/ 1000)],
      {0},
    );
    final committed = await _request(recoveryCommand(9, [0xa5]), {
      0xf0,
    }, replyTimeout: const Duration(seconds: 45));
    final status = DeviceIssuance.parse(
      await _request(issuanceStatusCommand(), {0xf0}),
    );
    _issuance = status;
    recoveryReply(committed, 9);
    if (!status.ready) {
      throw StateError(
        'The radio could not complete device recovery. Reconnect and try again.',
      );
    }
    return status;
  });

  void _startHeartbeat(int session, int epoch) {
    _heartbeat?.cancel();
    if (!_supportsForegroundLease || _eventReception) return;
    _heartbeat = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!_foreground || session != _generation || epoch != _foregroundEpoch) {
        _heartbeat?.cancel();
        return;
      }
      if (_heartbeatBusy) return;
      _heartbeatBusy = true;
      try {
        await _serial(() async {
          final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          if ((now - _lastClockSync).abs() >= 60) {
            await _request([6, ...uint32(now)], {0});
            _lastClockSync = now;
          }
          verifyForegroundReply(
            await _request(foregroundCommand(true), {0xf0}),
          );
        });
      } catch (error) {
        if (_foreground && session == _generation) {
          _groups.addError(error);
          await disconnect();
        }
      } finally {
        _heartbeatBusy = false;
      }
    });
  }

  @override
  void pauseReception() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _foreground = false;
    _foregroundEpoch++;
    _receiveEnabled = false;
    _waiting = false;
  }

  @override
  Future<void> resumeReception() {
    _foreground = true;
    _foregroundEpoch++;
    return _restartReception();
  }

  Future<void> _restartReception() {
    if (!_foreground ||
        connecting ||
        !_wantReceive ||
        _device == null ||
        _self == null) {
      return Future.value();
    }
    final epoch = _foregroundEpoch;
    if (_restartEpoch == epoch && _restartWork != null) return _restartWork!;
    _restartEpoch = epoch;
    final session = _generation;
    _receiveEnabled = false;
    _waiting = false;
    final work = () async {
      try {
        // DEVICE_QUERY clears any radio queue left from the previous foreground
        // session before new business payloads are accepted.
        await _serial(() async {
          await _request([22, 4], {13});
          if (_supportsForegroundLease) {
            verifyForegroundReply(
              await _request(
                foregroundCommand(true, eventDriven: _eventReception),
                {0xf0},
              ),
            );
          }
        });
        if (!_foreground ||
            epoch != _foregroundEpoch ||
            session != _generation) {
          return;
        }
        _receiveEnabled = true;
        _startHeartbeat(session, epoch);
        _scheduleDrain();
      } catch (error) {
        if (_foreground &&
            epoch == _foregroundEpoch &&
            session == _generation) {
          rethrow;
        }
      } finally {
        if (_restartEpoch == epoch) _restartWork = null;
      }
    }();
    _restartWork = work;
    return work;
  }

  @override
  bool get supportsHeatmap {
    final match = RegExp(r'^MioHere-(\d+)\.(\d+)\.(\d+)$').firstMatch(firmware);
    if (match == null) return false;
    final major = int.parse(match[1]!),
        minor = int.parse(match[2]!),
        patch = int.parse(match[3]!);
    return major > 0 || minor > 5 || (minor == 5 && patch >= 8);
  }

  final _groups = StreamController<GroupData>.broadcast();
  final _direct = StreamController<DirectData>.broadcast();
  final _connected = StreamController<bool>.broadcast();
  final _advertised = StreamController<void>.broadcast();

  BluetoothDevice? _device;
  BluetoothCharacteristic? _write;
  StreamSubscription<List<int>>? _notifications;
  StreamSubscription<BluetoothConnectionState>? _state;
  Uint8List? _self;
  String firmware = '';
  String hardware = '';
  int? batteryMillivolts;
  int? get batteryPercent => batteryPercentage(batteryMillivolts);
  Future<void> _queue = Future.value();
  void Function(Uint8List)? _reply;
  void Function()? _abort;
  int _generation = 0;
  int? _commandGeneration;
  int _maxChannels = 0;
  bool _draining = false;
  bool _waiting = false;
  bool _receiveEnabled = false;

  @override
  Uint8List? get publicKey => _self?.sublist(4, 36);
  String get name => _self == null ? '' : _cstring(_self!.sublist(58));
  String? get connectedId => _device?.remoteId.str;
  @override
  String? get firmwareVersion => firmware.isEmpty ? null : firmware;
  @override
  UpdateTarget? get updateTarget {
    final id = connectedId;
    final key = publicKey;
    if (id == null || key == null) return null;
    return (id: id, hardware: hardware, publicKey: hex(key));
  }

  @override
  Future<void> prepareFirmwareUpdate() => _serial(() async {
    final device = _device!;
    final generation = _generation;
    final services = await device.discoverServices();
    if (generation != _generation) throw StateError('Radio session changed');
    final dfu = Guid('00001530-1212-efde-1523-785feabcd123');
    if (!services.any((service) => service.uuid == dfu)) {
      throw StateError(
        'This firmware has no Bluetooth update service. Install a DFU-capable image over USB first.',
      );
    }
    // End the business lease before releasing GATT. Android may briefly retain
    // the physical link across clients; an old expiry must not cut off DFU.
    _heartbeat?.cancel();
    _heartbeat = null;
    _receiveEnabled = false;
    _waiting = false;
    if (_supportsForegroundLease) {
      verifyForegroundReply(await _request(foregroundCommand(false), {0xf0}));
    }
    // Native Nordic DFU owns the next GATT connection, including the buttonless
    // transition. Stop Companion traffic and release FlutterBluePlus first.
    await disconnect();
  });

  @override
  Future<void> reconnectAfterUpdate(String id) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        await connect(BluetoothDevice.fromId(id), refreshServices: true);
        return;
      } catch (error) {
        lastError = error;
      }
    }
    throw StateError('Could not reconnect after update: $lastError');
  }

  LoRaSettings? get loRaSettings {
    final self = _self;
    return self == null ? null : decodeLoRaSettings(self);
  }

  ({double latitude, double longitude})? get coordinates {
    final self = _self;
    if (self == null) return null;
    final data = ByteData.sublistView(self);
    return (
      latitude: data.getInt32(36, Endian.little) / 1000000,
      longitude: data.getInt32(40, Endian.little) / 1000000,
    );
  }

  @override
  Stream<GroupData> get groups => _groups.stream;
  @override
  Stream<DirectData> get direct => _direct.stream;
  @override
  Stream<bool> get connected => _connected.stream;
  Stream<void> get advertised => _advertised.stream;
  Stream<List<ScanResult>> get scans => FlutterBluePlus.scanResults;
  Stream<bool> get scanning => FlutterBluePlus.isScanning;

  Future<void> scan() => FlutterBluePlus.startScan(
    withServices: [_service],
    timeout: const Duration(seconds: 10),
  );

  Future<void> reconnect(String id) => connect(BluetoothDevice.fromId(id));

  @override
  Future<int?> readOutboundRelays(String publicKey) => _serial(() async {
    if (!businessReady) {
      throw StateError('Connect your radio to read route information');
    }
    try {
      final frame = await _request([30, ...fromHex(publicKey, 32)], {3});
      return decodeOutboundRelays(frame, publicKey);
    } on _Rejected catch (error) {
      if (error.code == 2) return null;
      rethrow;
    }
  });

  Future<void> reconnectSaved(String id) async {
    final device = BluetoothDevice.fromId(id);
    if (Platform.isAndroid &&
        await device.bondState.first.timeout(const Duration(seconds: 5)) !=
            BluetoothBondState.bonded) {
      throw StateError('Select the saved radio to reconnect or pair again.');
    }
    await connect(device);
  }

  /// User explicitly requests re-pairing after pressing the radio's RST.
  /// Keep App history and saved radio metadata; remove only Android's stale bond.
  Future<void> pairAgain(String id) async {
    await disconnect();
    final device = BluetoothDevice.fromId(id);
    if (Platform.isAndroid) {
      await device.removeBond();
    }
    await connect(device, refreshServices: true);
  }

  Future<BluetoothDevice> _freshAdvertisement(String id) async {
    // startScan clears the plugin's old results. An old result retained after
    // removeBond can fail with Android HCI255 even while the radio advertises.
    await FlutterBluePlus.startScan(
      withRemoteIds: [id],
      timeout: const Duration(seconds: 6),
    );
    try {
      final found = await FlutterBluePlus.scanResults
          .firstWhere(
            (items) => items.any(
              (item) =>
                  item.device.remoteId.str.toUpperCase() == id.toUpperCase(),
            ),
          )
          .timeout(const Duration(seconds: 8));
      return found
          .firstWhere(
            (item) =>
                item.device.remoteId.str.toUpperCase() == id.toUpperCase(),
          )
          .device;
    } finally {
      await FlutterBluePlus.stopScan();
    }
  }

  /// Returns whether the OS-level phone binding could be removed here.
  /// A failed/unsupported radio acknowledgement never removes the phone bond.
  Future<bool> unpairRadio(String id, {required bool clearOnRadio}) async {
    if (clearOnRadio) {
      await _serial(() async {
        if (connectedId != id || publicKey == null) {
          throw StateError('Connect this radio before removing its binding');
        }
        verifyUnpairReply(await _request(unpairCommand(), {0xf0}));
      });
    }
    if (connectedId == id) await disconnect();
    if (Platform.isAndroid) {
      await BluetoothDevice.fromId(id).removeBond();
      return true;
    }
    return false;
  }

  Future<void> connect(
    BluetoothDevice device, {
    bool refreshServices = false,
  }) async {
    await FlutterBluePlus.stopScan();
    await disconnect();
    if (Platform.isAndroid &&
        (refreshServices ||
            await device.bondState.first.timeout(const Duration(seconds: 5)) ==
                BluetoothBondState.none)) {
      device = await _freshAdvertisement(device.remoteId.str);
    }
    final session = _generation;
    _device = device;
    connecting = true;
    try {
      await device.connect(mtu: 247);
      if (session != _generation) throw StateError('Connection ended');
      if (refreshServices && Platform.isAndroid) {
        await device.clearGattCache();
        if (session != _generation) throw StateError('Connection ended');
      }
      _state = device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected &&
            session == _generation) {
          unawaited(disconnect());
        }
      });
      var services = await device.discoverServices();
      if (!services.any((item) => item.uuid == _service) &&
          Platform.isAndroid) {
        await device.clearGattCache();
        await Future<void>.delayed(const Duration(seconds: 1));
        if (session != _generation) throw StateError('Connection ended');
        services = await device.discoverServices();
      }
      if (!services.any((item) => item.uuid == _service)) {
        throw StateError(
          'Radio has no Companion service. It may still be in firmware update mode.',
        );
      }
      final service = services.firstWhere((item) => item.uuid == _service);
      if (session != _generation) throw StateError('Connection ended');
      _write = service.characteristics.firstWhere((item) => item.uuid == _rx);
      final tx = service.characteristics.firstWhere((item) => item.uuid == _tx);
      _notifications = tx.onValueReceived.listen((bytes) {
        if (session == _generation && bytes.isNotEmpty) {
          _receive(Uint8List.fromList(bytes));
        }
      });
      if (Platform.isAndroid) {
        await device.createBond(timeout: 90);
        if (session != _generation) throw StateError('Connection ended');
      }
      try {
        await tx.setNotifyValue(true);
      } on FlutterBluePlusException catch (error) {
        // Protected NUS characteristics can require a bond before their
        // notification descriptor can be written.
        if (!Platform.isAndroid || (error.code != 5 && error.code != 15)) {
          rethrow;
        }
        try {
          await device.createBond();
          if (session != _generation) throw StateError('Connection ended');
          await tx.setNotifyValue(true);
        } on FlutterBluePlusException {
          throw StateError(
            'Pairing did not finish. Press RST on the radio, then choose Pair again in MioHere. Confirm pairing on your phone if requested.',
          );
        }
      }
      if (session != _generation) throw StateError('Connection ended');
      await _serial(() async {
        final info = await _request([22, 4], {13});
        if (info.length < 4 || info[3] == 0) {
          throw const FormatException('Radio did not report channel capacity');
        }
        final self = await _request(
          [1, 1, ...List.filled(6, 0), ...ascii.encode('MioHere'), 0],
          {5},
        );
        if (self.length < 58) {
          throw const FormatException('Incomplete radio identity');
        }
        // Do not read or trust the radio RTC. Always set authoritative phone time.
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        await _request([6, ...uint32(now)], {0});
        _lastClockSync = now;
        if (session != _generation) throw StateError('Connection ended');
        _maxChannels = info[3];
        hardware = info.length >= 60 ? _cstring(info.sublist(20, 60)) : '';
        firmware = info.length >= 80 ? _cstring(info.sublist(60, 80)) : '';
        _self = self;
        if (supportsPrivateTags) {
          _issuance = DeviceIssuance.parse(
            await _request(issuanceStatusCommand(), {0xf0}),
          );
        }
        _backgroundReception =
            businessReady && await _startBackgroundReception();
        if (_backgroundReception) _foreground = true;
        _connected.add(true);
      });
    } catch (_) {
      if (session == _generation) await disconnect();
      rethrow;
    } finally {
      connecting = false;
      if (!_foreground) {
        // Give the native pairing confirmation's resume event time to arrive.
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (!_foreground) await disconnect();
      }
    }
  }

  void listenForMessages() {
    _wantReceive = true;
    unawaited(
      _restartReception().catchError((Object error) {
        if (_foreground) _groups.addError(error);
      }),
    );
  }

  Future<void> startBusinessReception() async {
    if (!businessReady) return;
    // A recovery-only connection starts without the Android receiver service.
    // Start it when restored material makes that same connection business-ready.
    if (_device != null && !_backgroundReception) {
      _backgroundReception = await _startBackgroundReception();
      if (_backgroundReception) _foreground = true;
    }
    listenForMessages();
  }

  Future<void> refreshReceptionLanguage() async {
    if (_backgroundReception) {
      _backgroundReception = await _startBackgroundReception();
    }
  }

  Future<void> readBattery() => _serial(() async {
    final response = await _request([20], {12});
    batteryMillivolts = response.length >= 3
        ? response[1] | (response[2] << 8)
        : null;
  });

  Future<void> advertise() async => throw UnsupportedError(
    'Native MeshCore adverts are not supported by MioHere',
  );

  @override
  Future<void> disconnect() async {
    _directIntroductions.clear();
    _backgroundReception = false;
    await BackgroundRadioSession.stop();
    _heartbeat?.cancel();
    _heartbeat = null;
    _generation++;
    final device = _device;
    final state = _state;
    final notifications = _notifications;
    _device = null;
    _state = null;
    _notifications = null;
    _write = null;
    _self = null;
    _maxChannels = 0;
    firmware = '';
    _issuance = null;
    hardware = '';
    batteryMillivolts = null;
    _receiveEnabled = false;
    _wantReceive = false;
    _waiting = false;
    _abort?.call();
    _connected.add(false);
    await state?.cancel();
    await notifications?.cancel();
    await device?.disconnect();
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final generation = _generation;
    final result = _queue.then((_) async {
      if (_write == null || generation != _generation) {
        throw StateError('Connect a radio first');
      }
      _commandGeneration = generation;
      try {
        return await operation();
      } finally {
        _commandGeneration = null;
      }
    });
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<Uint8List> _request(
    List<int> bytes,
    Set<int> codes, {
    void Function(Uint8List)? intermediate,
    Duration replyTimeout = const Duration(seconds: 8),
  }) async {
    final generation = _commandGeneration;
    final characteristic = _write;
    // A queue entry can issue several requests. A reconnect between
    // requests must not let it continue writing to a different radio.
    if (generation != _generation || characteristic == null) {
      throw StateError('Radio session changed');
    }
    // Each write is a complete MeshCore frame.
    if (bytes.length > characteristic.device.mtuNow - 3) {
      throw StateError('BLE MTU is too small for this message');
    }
    final waiter = Completer<Uint8List>();
    final timeout = waiter.future.timeout(replyTimeout);
    // Register before writing so a fast ERR or disconnect is handled.
    unawaited(timeout.then<void>((_) {}, onError: (Object _) {}));
    _abort = () {
      if (!waiter.isCompleted) {
        waiter.completeError(StateError('Radio disconnected'));
      }
    };
    _reply = (frame) {
      if (waiter.isCompleted) return;
      if (frame[0] == 1) {
        waiter.completeError(_Rejected(frame.length > 1 ? frame[1] : 0));
      } else if (codes.contains(frame[0])) {
        waiter.complete(frame);
      } else {
        intermediate?.call(frame);
      }
    };
    try {
      await characteristic.write(
        bytes,
        withoutResponse: !characteristic.properties.write,
      );
      final frame = await timeout;
      if (generation != _generation) throw StateError('Radio session changed');
      return frame;
    } on _Rejected {
      rethrow;
    } catch (_) {
      if (generation == _generation) await disconnect();
      rethrow;
    } finally {
      _abort = null;
      _reply = null;
    }
  }

  void _receive(Uint8List frame) {
    if (frame.isEmpty) return;
    switch (frame[0]) {
      case 0x82:
        final ack = decodeDirectAck(frame);
        if (ack != null) _directAcks.add(ack);
      case 0x80:
      case 0x8a:
        _advertised.add(null);
      case 0x83:
        _scheduleDrain();
      default:
        _reply?.call(frame);
    }
  }

  void _scheduleDrain() {
    _waiting = true;
    if (_draining || !_foreground || !_receiveEnabled || publicKey == null) {
      return;
    }
    _draining = true;
    final generation = _generation;
    unawaited(() async {
      try {
        while (_waiting &&
            _foreground &&
            _receiveEnabled &&
            generation == _generation) {
          _waiting = false;
          while (_foreground && _receiveEnabled && generation == _generation) {
            final frame = await _serial(() async {
              // A BLE event can wake iOS after its timers were suspended.
              // Correct the radio clock from the phone before reading payloads.
              final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
              if (_eventReception && (now - _lastClockSync).abs() >= 60) {
                await _request([6, ...uint32(now)], {0});
                _lastClockSync = now;
              }
              return _request([10], {7, 8, 10, 16, 17, 27});
            });
            if (generation != _generation || !_foreground || !_receiveEnabled) {
              return;
            }
            if (frame[0] == 10) break;
            if (frame[0] == 7 || frame[0] == 16) {
              final direct = decodeDirectMessage(frame);
              if (direct != null) _direct.add(direct);
            }
            if (frame[0] == 27) {
              if (frame.length >= 9 &&
                  frame[6] == 255 &&
                  frame[7] == 255 &&
                  frame.length >= 9 + frame[8]) {
                _groups.add(decodeBusinessFrame(frame));
              }
            }
          }
        }
      } catch (error) {
        if (_foreground && generation == _generation) _groups.addError(error);
      } finally {
        _draining = false;
        if (_waiting && publicKey != null) _scheduleDrain();
      }
    }());
  }

  @override
  Future<int> channel(String name, Uint8List key) => _serial(() async {
    final privateChannel =
        name == discoveryChannel || name.startsWith('#miohere-tag-');
    if (privateChannel && !supportsPrivateTags) {
      throw StateError('Update the radio firmware to protect Tag privacy');
    }
    if (privateChannel && supportsPrivateTags) {
      key = digestPrefix(ascii.encode('MioHere/v2/transport'), 16);
    }
    int? free;
    for (var index = 0; index < _maxChannels; index++) {
      final Uint8List frame;
      try {
        frame = await _request([31, index], {18});
      } on _Rejected catch (error) {
        if (error.code != 2) rethrow;
        free ??= index;
        continue;
      }
      if (frame.length < 50 || frame[1] != index) {
        throw const FormatException('Invalid channel response');
      }
      final current = _cstring(frame.sublist(2, 34));
      if (current.isEmpty) free ??= index;
      if (current == name && hex(frame.sublist(34, 50)) == hex(key)) {
        return index;
      }
      if (current == name && privateChannel && supportsPrivateTags) {
        free = index;
      }
    }
    if (free == null) {
      throw StateError('Radio has no free channel slot for $name');
    }
    final slot = free;
    final bytes = ascii.encode(name);
    await _request(
      [32, slot, ...bytes, ...List.filled(32 - bytes.length, 0), ...key],
      {0},
    );
    return slot;
  });

  @override
  Future<void> sendGroup(int slot, Uint8List payload) => _serial(() async {
    if (!businessReady) {
      throw StateError(
        'Restore the device issuance information before using Tag channels',
      );
    }
    await _request(
      [6, ...uint32(DateTime.now().millisecondsSinceEpoch ~/ 1000)],
      {0},
    );
    await _request([62, slot, 255, 255, 255, ...payload], {0});
  });

  @override
  Future<void> releaseChannel(String name, Uint8List key) => _serial(() async {
    if (supportsPrivateTags &&
        (name == discoveryChannel || name.startsWith('#miohere-tag-'))) {
      key = digestPrefix(ascii.encode('MioHere/v2/transport'), 16);
    }
    for (var index = 0; index < _maxChannels; index++) {
      try {
        final frame = await _request([31, index], {18});
        if (frame.length == 50 &&
            frame[1] == index &&
            _cstring(frame.sublist(2, 34)) == name &&
            hex(frame.sublist(34)) == hex(key)) {
          await _request([32, index, ...List.filled(48, 0)], {0});
          return;
        }
      } on _Rejected catch (error) {
        if (error.code != 2) rethrow;
      }
    }
  });

  Future<void> setCoordinates(double latitude, double longitude) =>
      _serial(() async {
        final bytes = ByteData(8)
          ..setInt32(0, (latitude * 1000000).round(), Endian.little)
          ..setInt32(4, (longitude * 1000000).round(), Endian.little);
        await _request([14, ...bytes.buffer.asUint8List()], {0});
        _self?.setRange(36, 44, bytes.buffer.asUint8List());
      });

  @override
  Future<List<Peer>> contacts() => _serial(() async {
    final peers = <Peer>[];
    await _request(
      [4],
      {4},
      intermediate: (frame) {
        if (frame.length >= 33 && frame[0] == 3) {
          final key = hex(frame.sublist(1, 33));
          peers.add((
            id: key,
            name: nodeLabel(hex(digestPrefix(fromHex(key, 32), 8))),
          ));
        }
      },
    );
    return peers;
  });

  @override
  Future<void> registerDirectPeer(String publicKey) => _serial(() async {
    if (!supportsDirect || !businessReady) {
      throw StateError(
        'Update and connect an authorized radio to use private messages',
      );
    }
    final key = fromHex(publicKey, 32);
    // Introduce our native MeshCore key when a heard peer becomes reply-capable,
    // before the user composes the first message. No Tag or coordinates are advertised.
    if (!_directIntroductions.contains(publicKey)) {
      await _request([7, 1], {0});
      _directIntroductions.add(publicKey);
    }
    var ambiguous = false;
    await _request(
      [4],
      {4},
      intermediate: (frame) {
        if (frame.length >= 33 &&
            frame[0] == 3 &&
            hex(frame.sublist(1, 7)) == publicKey.substring(0, 12) &&
            hex(frame.sublist(1, 33)) != publicKey) {
          ambiguous = true;
        }
      },
    );
    if (ambiguous) {
      throw const FormatException('Conflicting private message contact prefix');
    }
    try {
      final existing = await _request([30, ...key], {3});
      if (existing.length < 33 || hex(existing.sublist(1, 33)) != publicKey) {
        throw const FormatException('Radio contact identity mismatch');
      }
      return;
    } on _Rejected catch (e) {
      if (e.code != 2) rethrow;
    }
    final label = utf8.encode(nodeLabel(hex(digestPrefix(key, 8))));
    final stamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    await _request(
      [
        9,
        ...key,
        1,
        0,
        255,
        ...List.filled(64, 0),
        ...label,
        ...List.filled(32 - label.length, 0),
        ...uint32(stamp),
        ...List.filled(8, 0),
        ...uint32(stamp),
      ],
      {0},
    );
  });

  @override
  Future<DirectReceipt> transmitDirect(
    String publicKey,
    String text,
    int phoneTimestamp, {
    int attempt = 0,
  }) => _serial(() async {
    if (!supportsDirect || !businessReady) {
      throw StateError(
        'Update and connect an authorized radio to use private messages',
      );
    }
    final command = directTextCommand(
      publicKey,
      text,
      phoneTimestamp,
      attempt: attempt,
    );
    if (attempt > 0) {
      // A stale learned route must not make a user retry repeat the same dead path.
      await _request([13, ...fromHex(publicKey, 32)], {0});
    }
    if (attempt > 0 || !_directIntroductions.contains(publicKey)) {
      await _request([7, 1], {0});
      _directIntroductions.add(publicKey);
    }
    return decodeDirectReceipt(await _request(command, {6}));
  });

  @override
  Future<void> sendDirect(String key, String message) async {
    await registerDirectPeer(key);
    await transmitDirect(
      key,
      message,
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
  }

  @override
  Future<void> setAdvertLocation(bool enabled) => _serial(() async {
    final self = _self!;
    final telemetry = self[46] & (enabled ? 0xff : 0xf3);
    await _request([38, self[47], telemetry, enabled ? 1 : 0, self[44]], {0});
    self[46] = telemetry;
  });
}
