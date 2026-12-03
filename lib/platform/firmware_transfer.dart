import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'package:nordic_dfu/nordic_dfu.dart';
import 'package:path_provider/path_provider.dart';

import '../application/firmware_update.dart';
import '../protocol/firmware.dart';

class NordicFirmwareTransfer
    implements FirmwareTransfer, CancellableFirmwareTransfer {
  NordicFirmwareTransfer({int? debugAbortAtPercent})
    : _debugAbortAtPercent = kDebugMode
          ? debugAbortAtPercent ??
                const int.fromEnvironment('MIOHERE_DFU_ABORT_AT_PERCENT')
          : 0;
  final int _debugAbortAtPercent;
  bool _testAbortIssued = false;
  bool _stopRequested = false;
  bool _nativeActive = false;

  @override
  Future<void> cancel(String id) async {
    _stopRequested = true;
    if (_nativeActive) {
      await NordicDfu().abortDfu(address: id);
    } else if (Platform.isAndroid) {
      await BluetoothDevice.fromId(id).disconnect(queue: false);
    }
  }

  @override
  Future<void> upload(
    String id,
    FirmwareImage image,
    void Function(int percent, String status) progress,
  ) async {
    _stopRequested = false;
    try {
      if (Platform.isAndroid) await _refreshServices(id);
    } catch (_) {
      if (_stopRequested) throw StateError('Firmware update was interrupted');
      rethrow;
    }
    if (_stopRequested) throw StateError('Firmware update was interrupted');
    await _upload(id, image, progress, true);
  }

  Future<void> _refreshServices(String id) async {
    final device = BluetoothDevice.fromId(id);
    try {
      await device.connect(mtu: null);
      await device.clearGattCache();
    } catch (_) {
      if (_stopRequested) throw StateError('Firmware update was interrupted');
      rethrow;
    } finally {
      await device.disconnect();
    }
  }

  Future<void> _upload(
    String id,
    FirmwareImage image,
    void Function(int, String) progress,
    bool recoverCache,
  ) async {
    if (!Platform.isAndroid && !Platform.isIOS) {
      throw UnsupportedError('Firmware update is supported on Android and iOS');
    }
    final root = await Directory(
      '${(await getTemporaryDirectory()).path}/ihere-dfu',
    ).create(recursive: true);
    final directory = await root.createTemp('upload-');
    final file = File('${directory.path}/firmware.zip');
    Object? failure;
    var listening = true;
    final terminal = Completer<void>();
    void done() {
      if (!terminal.isCompleted) terminal.complete();
    }

    void report(int percent, String status) {
      if (listening) progress(percent, status);
    }

    try {
      await file.writeAsBytes(image.zip, flush: true);
      if (_stopRequested) throw StateError('Firmware update was interrupted');
      _nativeActive = true;
      await NordicDfu()
          .startDfu(
            id,
            file.path,
            name: image.hardware,
            numberOfPackets: 12,
            androidParameters: const AndroidParameters(
              keepBond: true,
              packetReceiptNotificationsEnabled: true,
              startAsForegroundService: true,
              numberOfRetries: 2,
              rebootTime: 1500,
              // Adafruit Legacy DFU packet characteristic accepts 20-byte writes.
              disableMtuRequest: true,
              currentMtu: 23,
            ),
            darwinParameters: const DarwinParameters(
              packetReceiptNotificationParameter: 12,
              connectionTimeout: 30,
            ),
            dfuEventHandler: DfuEventHandler(
              onEnablingDfuMode: (_) => report(0, 'Preparing the radio'),
              onProgressChanged: (_, percent, speed, average, part, total) {
                report(percent, 'Uploading firmware · $percent%');
                if (kDebugMode &&
                    _debugAbortAtPercent > 0 &&
                    !_testAbortIssued &&
                    percent >= _debugAbortAtPercent) {
                  _testAbortIssued = true;
                  unawaited(
                    NordicDfu().abortDfu(address: id).catchError((
                      Object error,
                    ) {
                      failure = error;
                      done();
                      return null;
                    }),
                  );
                }
              },
              onFirmwareValidating: (_) => report(100, 'Validating firmware'),
              onDfuCompleted: (_) => done(),
              onDfuAborted: (_) {
                failure = StateError('Firmware update was interrupted');
                done();
              },
              onError: (_, code, type, message) {
                failure = StateError('DFU error $code: $message');
                done();
              },
            ),
          )
          .timeout(
            const Duration(minutes: 10),
            onTimeout: () async {
              await NordicDfu()
                  .abortDfu(address: id)
                  .timeout(const Duration(seconds: 10));
              throw TimeoutException(
                'Firmware update timed out. Keep the radio powered and retry.',
              );
            },
          );
      // Events and the method result travel on separate channels. Allow the
      // terminal event to arrive after the native method result.
      await terminal.future.timeout(const Duration(seconds: 5));
      if (failure != null) throw failure!;
    } on PlatformException catch (error) {
      if (!Platform.isAndroid ||
          !recoverCache ||
          error.code != '1' ||
          !(error.message?.contains('GATT INVALID HANDLE') ?? false)) {
        rethrow;
      }
      _nativeActive = false;
      listening = false;
      progress(0, 'Preparing the Bluetooth connection');
      await _refreshServices(id);
      await _upload(id, image, progress, false);
    } finally {
      _nativeActive = false;
      listening = false;
      // The native startDfu future ends when the transfer terminates.
      await directory.delete(recursive: true);
    }
  }
}
