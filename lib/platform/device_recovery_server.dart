import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../application/device_recovery.dart';
import '../application/online_service.dart';

DeviceRecoveryService configuredRecoveryService() {
  const url = String.fromEnvironment('MIOHERE_RECOVERY_URL');
  return recoveryServiceFor(url);
}

DeviceRecoveryService recoveryServiceFor(
  String url, {
  HttpClient Function(SecurityContext? context)? clientFactory,
}) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw StateError(
      'Device recovery is temporarily unavailable. Please try again later.',
    );
  }
  final origin = uri.origin;
  return DeviceRecoveryService(
    origin,
    (path, body) => onlineRequest(() async {
      const timeout = Duration(seconds: 35);
      SecurityContext? context;
      const ca = String.fromEnvironment('MIOHERE_DEV_CA_PEM');
      if (kDebugMode &&
          ca.isNotEmpty &&
          (uri.host == 'localhost' || uri.host == '127.0.0.1')) {
        context = SecurityContext(withTrustedRoots: true)
          ..setTrustedCertificatesBytes(base64Decode(ca));
      }
      final client =
          (clientFactory?.call(context) ?? HttpClient(context: context))
            ..connectionTimeout = const Duration(seconds: 12);
      try {
        final request = await client
            .postUrl(uri.resolve(path))
            .timeout(timeout);
        request.followRedirects = false;
        request.headers.contentType = ContentType.json;
        final encoded = utf8.encode(jsonEncode(body));
        request.contentLength = encoded.length;
        request.add(encoded);
        final response = await request.close().timeout(timeout);
        if (response.statusCode != 200) {
          if (response.statusCode >= 500 || response.statusCode == 429) {
            throw const OnlineServiceException(OnlineFailure.unavailable);
          }
          throw StateError(
            'The recovery service could not authorize this request. Check your credential and try again.',
          );
        }
        final bytes = <int>[];
        await for (final part in response.timeout(timeout)) {
          if (bytes.length + part.length > 8192) {
            throw const FormatException('Invalid recovery service response');
          }
          bytes.addAll(part);
        }
        final decoded = jsonDecode(utf8.decode(bytes));
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Invalid recovery service response');
        }
        return decoded;
      } finally {
        client.close(force: true);
      }
    }),
  );
}
