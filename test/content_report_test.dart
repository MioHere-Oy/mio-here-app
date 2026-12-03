import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/content_report.dart';

void main() {
  const node = '0123456789abcdef';

  test(
    'report serializes only explicit selection and keeps retry identity',
    () {
      final report = ContentReport(
        senderNodeId: node,
        reason: ContentReportReason.personalData,
        messageText: 'Selected message 👋',
        receivedAt: 1796292000000,
      );
      final encoded = jsonEncode(report.toJson());
      expect(jsonEncode(report.toJson()), encoded);
      expect(report.toJson().keys.toSet(), {
        'schema_version',
        'client_request_id',
        'subject',
        'sender_node_id',
        'message',
        'reason_code',
      });
      expect(report.toJson()['reason_code'], 'personal_data');
      expect(report.requestId, matches(r'^[a-f0-9]{32}$'));
      expect(report.toJson()['message'], {
        'text': 'Selected message 👋',
        'received_at': 1796292000000,
      });
    },
  );

  test('node report has no message or fabricated timestamp', () {
    final report = ContentReport(
      senderNodeId: node,
      reason: ContentReportReason.spam,
    );
    expect(report.toJson()['subject'], 'node');
    expect(report.toJson().containsKey('message'), false);
  });

  test('invalid or over-limit selections fail before any transmission', () {
    expect(
      () =>
          ContentReport(senderNodeId: 'self', reason: ContentReportReason.spam),
      throwsFormatException,
    );
    expect(
      () =>
          ContentReport(senderNodeId: node, reason: ContentReportReason.other),
      throwsFormatException,
    );
    expect(
      () => ContentReport(
        senderNodeId: node,
        reason: ContentReportReason.spam,
        messageText: '👋' * 513,
        receivedAt: 1,
      ),
      throwsFormatException,
    );
    expect(
      () => ContentReport(
        senderNodeId: node,
        reason: ContentReportReason.other,
        reasonText: 'ä' * 501,
      ),
      throwsFormatException,
    );
    expect(
      () => ContentReport(
        senderNodeId: node,
        reason: ContentReportReason.spam,
        receivedAt: 1,
      ),
      throwsFormatException,
    );
  });
}
