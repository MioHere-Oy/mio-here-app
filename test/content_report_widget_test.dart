import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/content_report.dart';
import 'package:miohere_app/platform/content_report_server.dart';
import 'package:miohere_app/ui/content_report_page.dart';

class ReportServer extends ContentReportServer {
  ReportServer() : super('https://example.invalid/reports');
  final calls = <ContentReport>[];
  bool fail = false;
  @override
  Future<ContentReportPolicy> policy() async => const ContentReportPolicy(
    operator: 'TEST operator',
    contact: 'test@example.invalid',
    privacyUrl: 'https://example.invalid/privacy',
    retentionDays: 30,
  );
  @override
  Future<String> submit(ContentReport report) async {
    calls.add(report);
    if (fail) throw Exception('offline');
    return 'receipt_1';
  }
}

Future<void> tap(WidgetTester tester, String label) async {
  final finder = find.text(label);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'selection preview sends nothing; explicit retry keeps selection',
    (tester) async {
      final server = ReportServer()..fail = true;
      await tester.pumpWidget(
        MaterialApp(
          home: ContentReportPage(
            node: '0123456789abcdef',
            text: 'Only this message',
            receivedAt: 1796292000000,
            server: server,
          ),
        ),
      );
      expect(server.calls, isEmpty);
      await tap(tester, 'Review report');
      expect(server.calls, isEmpty);
      expect(find.text('Only this message'), findsOneWidget);
      await tap(tester, 'Confirm and submit report');
      expect(server.calls, hasLength(1));
      await tester.pump(const Duration(seconds: 30));
      expect(server.calls, hasLength(1));
      server.fail = false;
      await tap(tester, 'Retry report');
      expect(server.calls, hasLength(2));
      expect(identical(server.calls.first, server.calls.last), isTrue);
      expect(find.text('Receipt: receipt_1'), findsOneWidget);
    },
  );

  testWidgets('unconfigured service cannot submit a report', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ContentReportPage(
          node: '0123456789abcdef',
          server: ContentReportServer(''),
        ),
      ),
    );
    await tap(tester, 'Review report');
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Confirm and submit report'),
    );
    expect(button.onPressed, isNull);
    expect(
      find.text(
        'Reporting is temporarily unavailable. You can still ignore this node locally.',
      ),
      findsOneWidget,
    );
  });
}
