import 'dart:async';

/// Reboot can close GATT before Android completes the write. A write error
/// alone is never accepted: the link must actually disconnect.
Future<void> awaitRestartDisconnect({
  required Future<void> Function() send,
  required Future<void> disconnected,
  Duration timeout = const Duration(seconds: 15),
}) async {
  Object? writeFailure;
  try {
    await send();
  } catch (error) {
    writeFailure = error;
  }
  try {
    await disconnected.timeout(timeout);
  } catch (_) {
    if (writeFailure != null) throw writeFailure;
    rethrow;
  }
}
