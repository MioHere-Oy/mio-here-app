import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../application/online_service.dart';

Future<String> fetchDirectory(String url) async =>
    utf8.decode(await fetchHttpsBytes(url, maxBytes: 256 * 1024));

Future<Uint8List> fetchHttpsBytes(String url, {required int maxBytes}) =>
    onlineRequest(() async {
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('An HTTPS server URL is required');
      }
      const timeout = Duration(seconds: 12);
      SecurityContext? context;
      const devCa = String.fromEnvironment('MIOHERE_DEV_CA_PEM');
      if (kDebugMode &&
          devCa.isNotEmpty &&
          (uri.host == 'localhost' || uri.host == '127.0.0.1')) {
        context = SecurityContext(withTrustedRoots: true)
          ..setTrustedCertificatesBytes(base64Decode(devCa));
      }
      final client = HttpClient(context: context)..connectionTimeout = timeout;
      try {
        final request = await client.getUrl(uri).timeout(timeout);
        request.followRedirects = false;
        final response = await request.close().timeout(timeout);
        if (response.statusCode != 200) {
          throw HttpException(
            'Server returned HTTP ${response.statusCode}',
            uri: uri,
          );
        }
        final data = <int>[];
        await for (final part in response.timeout(timeout)) {
          if (data.length + part.length > maxBytes) {
            throw const FormatException(
              'Server response exceeds the allowed size',
            );
          }
          data.addAll(part);
        }
        return Uint8List.fromList(data);
      } finally {
        client.close(force: true);
      }
    });
