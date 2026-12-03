import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 10),
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    final directory = Directory('ios-store-media');
    await directory.create(recursive: true);
    final screenshots = data?['screenshots'] as List<dynamic>? ?? [];
    final profile =
        Platform.environment['MIOHERE_IOS_DEVICE_PROFILE'] ?? 'iphone-medium';
    final accepted = switch (profile) {
      'iphone-medium' => {(1179, 2556), (1206, 2622)},
      'iphone-large' => {(1260, 2736), (1290, 2796), (1320, 2868)},
      'ipad' => {(2064, 2752), (2048, 2732)},
      _ => throw StateError('Unknown screenshot display profile: $profile'),
    };
    final manifest = <Map<String, Object>>[];
    for (final entry in screenshots) {
      final item = Map<String, dynamic>.from(entry as Map);
      final name = item['screenshotName'] as String;
      if (name != '99-failure' &&
          !RegExp(r'^0[1-4]-[a-z-]+-(en|fi)$').hasMatch(name)) {
        throw StateError('Unexpected screenshot name: $name');
      }
      final bytes = List<int>.from(item['bytes'] as List);
      if (bytes.isEmpty) throw StateError('Empty screenshot: $name');
      await File('${directory.path}/$name.png').writeAsBytes(bytes);
      if (bytes.length < 24 ||
          bytes.take(8).join(',') != '137,80,78,71,13,10,26,10') {
        throw StateError('Invalid native PNG screenshot: $name');
      }
      final header = ByteData.sublistView(Uint8List.fromList(bytes));
      final size = (header.getUint32(16), header.getUint32(20));
      if (!accepted.contains(size)) {
        throw StateError('Unexpected $profile image dimensions: $name $size');
      }
      manifest.add({
        'name': name,
        'width': size.$1,
        'height': size.$2,
        'bytes': bytes.length,
      });
    }
    await File(
      '${directory.path}/manifest.json',
    ).writeAsString(jsonEncode({'profile': profile, 'images': manifest}));
    final regular = manifest
        .where((item) => item['name'] != '99-failure')
        .length;
    if (regular != 8) {
      throw StateError(
        'Expected eight real App screenshots; received $regular',
      );
    }
  },
);
