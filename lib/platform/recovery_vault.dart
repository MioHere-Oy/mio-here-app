import 'package:flutter/services.dart';
import '../application/recovery_credentials.dart';

/// Native stores use platform-protected, device-local storage. There is no
/// plaintext preferences fallback. Portable backups use RecoveryFile separately.
class PlatformRecoveryVault implements RecoveryVault {
  static const _channel = MethodChannel('miohere/recovery-vault');
  @override
  Future<String?> read() => _channel.invokeMethod<String>('read');
  @override
  Future<void> write(String value) =>
      _channel.invokeMethod<void>('write', {'value': value});
}
