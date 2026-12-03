import 'dart:convert';
import 'dart:io';
import '../application/content_report.dart';
import '../application/online_service.dart';

class ContentReportPolicy {
  const ContentReportPolicy({
    required this.operator,
    required this.contact,
    required this.privacyUrl,
    required this.retentionDays,
  });
  final String operator;
  final String contact;
  final String privacyUrl;
  final int retentionDays;
  factory ContentReportPolicy.parse(Map<String, dynamic> data) {
    final operator = data['operator'], contact = data['contact'];
    final privacy = data['privacy_url'], days = data['retention_days'];
    final uri = privacy is String ? Uri.tryParse(privacy) : null;
    if (data['schema_version'] != 1 ||
        data['available'] != true ||
        operator is! String ||
        operator.trim().isEmpty ||
        operator.length > 200 ||
        contact is! String ||
        contact.trim().isEmpty ||
        contact.length > 254 ||
        privacy is! String ||
        privacy.length > 2048 ||
        uri?.scheme != 'https' ||
        uri!.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        days is! int ||
        days < 1 ||
        days > 90) {
      throw const FormatException('Invalid report service policy');
    }
    return ContentReportPolicy(
      operator: operator,
      contact: contact,
      privacyUrl: privacy,
      retentionDays: days,
    );
  }
}

class ContentReportServer {
  ContentReportServer(this.url, {HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;
  final String url;
  final HttpClient Function() _clientFactory;
  bool get configured {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment;
  }

  Future<ContentReportPolicy> policy() => onlineRequest(() async {
    if (!configured) {
      throw const OnlineServiceException(OnlineFailure.unavailable);
    }
    final client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client
          .getUrl(Uri.parse('$url/policy'))
          .timeout(const Duration(seconds: 12));
      request.followRedirects = false;
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200 ||
          response.headers.contentType?.mimeType != 'application/json') {
        throw const OnlineServiceException(OnlineFailure.unavailable);
      }
      final bytes = <int>[];
      await for (final part in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + part.length > 8192) {
          throw const FormatException('Invalid report service policy');
        }
        bytes.addAll(part);
      }
      final data = jsonDecode(utf8.decode(bytes));
      if (data is! Map<String, dynamic>) {
        throw const FormatException('Invalid report service policy');
      }
      return ContentReportPolicy.parse(data);
    } finally {
      client.close(force: true);
    }
  });

  Future<String> submit(ContentReport report) => onlineRequest(() async {
    if (!configured) {
      throw const OnlineServiceException(OnlineFailure.unavailable);
    }
    final bytes = utf8.encode(jsonEncode(report.toJson()));
    if (bytes.length > 8192) {
      throw const FormatException('Report exceeds the allowed size');
    }
    final client = _clientFactory()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client
          .postUrl(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.contentLength = bytes.length;
      request.add(bytes);
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200 && response.statusCode != 201) {
        throw const OnlineServiceException(OnlineFailure.unavailable);
      }
      if (response.headers.contentType?.mimeType != 'application/json') {
        throw const FormatException('Invalid report receipt');
      }
      final result = <int>[];
      await for (final part in response.timeout(const Duration(seconds: 20))) {
        if (result.length + part.length > 8192) {
          throw const FormatException('Invalid report receipt');
        }
        result.addAll(part);
      }
      final decoded = jsonDecode(utf8.decode(result));
      if (decoded is! Map<String, dynamic> ||
          decoded['schema_version'] != 1 ||
          decoded['status'] != 'received' ||
          decoded['receipt_id'] is! String ||
          !RegExp(
            r'^[a-zA-Z0-9_-]{1,80}$',
          ).hasMatch(decoded['receipt_id'] as String)) {
        throw const FormatException('Invalid report receipt');
      }
      return decoded['receipt_id'] as String;
    } finally {
      client.close(force: true);
    }
  });
}

final configuredContentReports = ContentReportServer(
  const String.fromEnvironment('MIOHERE_REPORT_URL'),
);
