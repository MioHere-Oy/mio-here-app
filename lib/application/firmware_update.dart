import 'user_error.dart';
import 'package:flutter/foundation.dart';

import '../protocol/firmware.dart';

typedef UpdateTarget = ({String id, String hardware, String publicKey});

abstract interface class FirmwareRadio {
  UpdateTarget? get updateTarget;
  String? get firmwareVersion;
  Future<void> prepareFirmwareUpdate();
  Future<void> reconnectAfterUpdate(String id);
}

abstract interface class FirmwareTransfer {
  Future<void> upload(
    String id,
    FirmwareImage image,
    void Function(int percent, String status) progress,
  );
}

abstract interface class CancellableFirmwareTransfer {
  Future<void> cancel(String id);
}

enum UpdatePhase {
  ready,
  preparing,
  transferring,
  reconnecting,
  complete,
  failed,
  reconnectFailed,
}

class _FirmwareVersionMismatch extends StateError {
  _FirmwareVersionMismatch()
    : super(
        'The radio has not switched to this firmware version. Keep it powered and retry the update.',
      );
}

class FirmwareUpdate extends ChangeNotifier {
  FirmwareUpdate(
    this.radio,
    this.transfer,
    this.image,
    this.target, {
    this.afterReconnect,
    this.beforeStart,
    this.recovering = false,
  }) {
    image.checkHardware(target.hardware);
    if (recovering) {
      _released = true;
      phase = UpdatePhase.failed;
      status = 'Check the previous update before trying again.';
    }
  }
  final FirmwareRadio radio;
  final FirmwareTransfer transfer;
  final FirmwareImage image;
  final UpdateTarget target;
  final Future<void> Function()? afterReconnect;
  final Future<void> Function()? beforeStart;
  final bool recovering;
  UpdatePhase phase = UpdatePhase.ready;
  int percent = 0;
  String status = 'Ready to update';
  String? error;
  bool _released = false;
  bool stopping = false;
  bool get canStop =>
      phase == UpdatePhase.transferring &&
      !stopping &&
      transfer is CancellableFirmwareTransfer;

  Future<void> stop() async {
    if (!canStop) return;
    stopping = true;
    status = 'Stopping update…';
    notifyListeners();
    try {
      await (transfer as CancellableFirmwareTransfer).cancel(target.id);
    } catch (exception) {
      error = userError(exception);
      stopping = false;
      notifyListeners();
    }
  }

  bool get active =>
      phase == UpdatePhase.preparing ||
      phase == UpdatePhase.transferring ||
      phase == UpdatePhase.reconnecting;

  void _set(UpdatePhase next, String text) {
    phase = next;
    status = text;
    notifyListeners();
  }

  Future<void> start() async {
    if (active ||
        phase == UpdatePhase.complete ||
        phase == UpdatePhase.reconnectFailed) {
      return;
    }
    error = null;
    stopping = false;
    percent = 0;
    _set(UpdatePhase.preparing, 'Preparing radio');
    try {
      await beforeStart?.call();
      var current = radio.updateTarget;
      if (current == null && !_released) {
        await radio.reconnectAfterUpdate(target.id);
        current = radio.updateTarget;
      }
      // After a failed transfer the known target may still be in bootloader
      // mode. Native DFU reconnects to that target; never select by name alone.
      if (current != null && current != target) {
        throw StateError(
          'Radio changed. Close this update and select its package again.',
        );
      }
      if (!_released || current != null) {
        if (current != target) {
          throw StateError('Reconnect the selected radio first');
        }
        await radio.prepareFirmwareUpdate();
        _released = true;
      }
      _set(UpdatePhase.transferring, 'Connecting to firmware updater');
      await transfer.upload(target.id, image, (value, text) {
        if (stopping) return;
        percent = value.clamp(0, 100);
        _set(UpdatePhase.transferring, text);
      });
    } catch (exception) {
      error = userError(exception);
      _set(UpdatePhase.failed, 'Update did not finish');
      return;
    }
    await reconnect();
  }

  Future<void> reconnect() async {
    if (active && phase != UpdatePhase.transferring) return;
    error = null;
    percent = 100;
    _set(
      UpdatePhase.reconnecting,
      recovering
          ? 'Checking the radio firmware version…'
          : 'Firmware transferred. Reconnecting to radio…',
    );
    try {
      await radio.reconnectAfterUpdate(target.id);
      final current = radio.updateTarget;
      if (current == null) {
        throw StateError('Radio disconnected. Reconnect to finish the update.');
      }
      if (current != target) {
        throw StateError('Radio identity or hardware changed after update');
      }
      if (radio.firmwareVersion != image.version) {
        throw _FirmwareVersionMismatch();
      }
      await afterReconnect?.call();
      _set(UpdatePhase.complete, 'Update complete. Radio reconnected.');
    } catch (exception) {
      error = userError(exception);
      if (exception is _FirmwareVersionMismatch) {
        _set(UpdatePhase.failed, 'Update did not finish');
      } else {
        _set(UpdatePhase.reconnectFailed, 'Radio reconnection needs attention');
      }
    }
  }
}
