import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:miohere_app/application/content_report.dart';
import 'package:miohere_app/application/online_service.dart';
import 'package:miohere_app/platform/content_report_server.dart';

class Headers implements HttpHeaders {
  @override
  ContentType? contentType = ContentType.json;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Response extends Stream<List<int>> implements HttpClientResponse {
  Response(this.statusCode, this.body);
  @override
  final int statusCode;
  final String body;
  @override
  final headers = Headers();
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(utf8.encode(body)).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Request implements HttpClientRequest {
  Request(this.response);
  final Response response;
  final bytes = <int>[];
  @override
  final headers = Headers();
  @override
  bool followRedirects = true;
  @override
  int contentLength = -1;
  @override
  void add(List<int> data) => bytes.addAll(data);
  @override
  Future<HttpClientResponse> close() async => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Client implements HttpClient {
  Client(this.request);
  final Request request;
  Uri? posted;
  bool closed = false;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    posted = url;
    return request;
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    posted = url;
    return request;
  }

  @override
  void close({bool force = false}) => closed = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('policy is obtained without submitting selected content', () async {
    final client = Client(
      Request(
        Response(
          200,
          jsonEncode({
            'schema_version': 1,
            'available': true,
            'operator': 'TEST operator',
            'contact': 'test@example.invalid',
            'privacy_url': 'https://example.invalid/privacy',
            'retention_days': 30,
          }),
        ),
      ),
    );
    final policy = await ContentReportServer(
      'https://example.invalid/reports',
      clientFactory: () => client,
    ).policy();
    expect(policy.retentionDays, 30);
    expect(client.posted.toString(), 'https://example.invalid/reports/policy');
    expect(client.request.bytes, isEmpty);
    expect(client.request.followRedirects, isFalse);
    expect(client.closed, isTrue);
  });
  test('unavailable or incomplete operational policy fails closed', () {
    final valid = <String, dynamic>{
      'schema_version': 1,
      'available': true,
      'operator': 'TEST operator',
      'contact': 'test@example.invalid',
      'privacy_url': 'https://example.invalid/privacy',
      'retention_days': 30,
    };
    for (final patch in [
      {'operator': ''},
      {'contact': ''},
      {'available': false},
      {'retention_days': 0},
      {'retention_days': 91},
      {'privacy_url': 'http://example.invalid/privacy'},
    ]) {
      expect(
        () => ContentReportPolicy.parse({...valid, ...patch}),
        throwsFormatException,
      );
    }
  });
  ContentReport selection() => ContentReport(
    senderNodeId: '0123456789abcdef',
    reason: ContentReportReason.spam,
    messageText: 'Selected 👋',
    receivedAt: 1,
  );
  test(
    'only selection goes to exact HTTPS endpoint; redirects disabled',
    () async {
      final report = selection();
      final request = Request(
        Response(
          201,
          '{"schema_version":1,"receipt_id":"r_1","status":"received"}',
        ),
      );
      final client = Client(request);
      final service = ContentReportServer(
        'https://example.invalid/reports',
        clientFactory: () => client,
      );
      expect(await service.submit(report), 'r_1');
      expect(client.posted.toString(), 'https://example.invalid/reports');
      expect(request.followRedirects, isFalse);
      expect(jsonDecode(utf8.decode(request.bytes)), report.toJson());
      expect(request.contentLength, request.bytes.length);
      expect(client.closed, isTrue);
    },
  );
  test('redirect and unavailable responses never become a success', () async {
    for (final code in [302, 409, 429, 503]) {
      final client = Client(Request(Response(code, '{}')));
      await expectLater(
        ContentReportServer(
          'https://example.invalid/reports',
          clientFactory: () => client,
        ).submit(selection()),
        throwsA(isA<OnlineServiceException>()),
      );
      expect(client.closed, isTrue);
    }
  });
  test('malformed, over-limit and non-JSON receipts fail closed', () async {
    for (final response in [
      Response(201, '{"receipt_id":"r_1","status":"received"}'),
      Response(
        201,
        '{"schema_version":1,"receipt_id":"r_1","status":"closed"}',
      ),
      Response(201, 'x' * 8193),
      Response(201, '{}')..headers.contentType = ContentType.html,
    ]) {
      final client = Client(Request(response));
      await expectLater(
        ContentReportServer(
          'https://example.invalid/reports',
          clientFactory: () => client,
        ).submit(selection()),
        throwsFormatException,
      );
      expect(client.closed, isTrue);
    }
  });
  test('unsafe configuration creates no HTTP client', () async {
    for (final url in [
      '',
      'http://example.invalid/reports',
      'https://user:secret@example.invalid/reports',
      'https://example.invalid/reports?q=x',
    ]) {
      var created = false;
      final service = ContentReportServer(
        url,
        clientFactory: () {
          created = true;
          throw StateError('must not create client');
        },
      );
      await expectLater(
        service.submit(selection()),
        throwsA(isA<OnlineServiceException>()),
      );
      expect(created, isFalse);
    }
  });
}
