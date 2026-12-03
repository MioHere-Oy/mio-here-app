import 'dart:io';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 10),
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    final directory = Directory('ios-store-media');
    await directory.create(recursive: true);
    final screenshots = data?['screenshots'] as List<dynamic>? ?? [];
    for (final entry in screenshots) {
      final item = Map<String, dynamic>.from(entry as Map);
      final name = item['screenshotName'] as String;
      if (!RegExp(r'^0[1-4]-[a-z-]+-(en|fi)$').hasMatch(name)) {
        throw StateError('Unexpected screenshot name: $name');
      }
      final bytes = List<int>.from(item['bytes'] as List);
      if (bytes.isEmpty) throw StateError('Empty screenshot: $name');
      await File('${directory.path}/$name.png').writeAsBytes(bytes);
    }
    if (screenshots.length != 8) {
      throw StateError(
        'Expected eight real App screenshots; received ${screenshots.length}',
      );
    }
  },
);
