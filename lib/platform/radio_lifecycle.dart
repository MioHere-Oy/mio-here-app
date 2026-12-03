import 'dart:async';
import 'package:flutter/widgets.dart';

abstract interface class ForegroundRadio {
  bool get connecting;
  bool get backgroundReception;
  void pauseReception();
  Future<void> resumeReception();
  Future<void> disconnect();
}

/// A live background receiver stays active; a stopped session has no inbox.
class RadioLifecycle with WidgetsBindingObserver {
  RadioLifecycle(this.radio, {required this.onError});
  final ForegroundRadio radio;
  final void Function(Object) onError;
  bool _suspended = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_suspended) return;
      _suspended = false;
      unawaited(
        radio.resumeReception().catchError((Object error) {
          if (!_suspended) onError(error);
        }),
      );
    } else if ([
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ].contains(state)) {
      if (state != AppLifecycleState.detached && radio.backgroundReception) {
        return;
      }
      if (_suspended) return;
      _suspended = true;
      radio.pauseReception();
      // Do not tear down an OS pairing prompt. A connection which finishes
      // while still backgrounded is released by the adapter's connect finally.
      if (!radio.connecting) unawaited(radio.disconnect().catchError(onError));
    }
  }
}
