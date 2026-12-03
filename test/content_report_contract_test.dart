import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/content_report.dart';
import 'package:miohere_app/application/online_service.dart';
import 'package:miohere_app/platform/content_report_server.dart';

void main() {
  final certificate = Platform.environment['MIOHERE_REPORT_TEST_CA'];
  final endpoint = Platform.environment['MIOHERE_REPORT_TEST_URL'];
  test(
    'local HTTPS report persists and returns the same receipt on retry',
    () async {
      final uri = Uri.parse(endpoint!);
      // This explicitly synthetic test must never submit to a public deployment.
      expect(uri.scheme, 'https');
      expect(uri.host, 'localhost');
      expect(uri.path, '/reports');
      final context = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificates(certificate!);
      final server = ContentReportServer(
        endpoint,
        clientFactory: () => HttpClient(context: context),
      );
      final report = ContentReport(
        senderNodeId: '0123456789abcdef',
        reason: ContentReportReason.spam,
        messageText: 'SYNTHETIC CONTRACT TEST ONLY 👋',
        receivedAt: DateTime.now().millisecondsSinceEpoch,
      );
      final receipt = await server.submit(report);
      expect(await server.submit(report), receipt);
      final changed = ContentReport(
        senderNodeId: report.senderNodeId,
        reason: ContentReportReason.threats,
        messageText: report.messageText,
        receivedAt: report.receivedAt,
        requestId: report.requestId,
      );
      await expectLater(
        server.submit(changed),
        throwsA(isA<OnlineServiceException>()),
      );
      expect(receipt, isNotEmpty);
    },
    skip: certificate == null || endpoint == null
        ? 'Set explicit localhost HTTPS TEST URL and public TEST certificate'
        : false,
  );
}
