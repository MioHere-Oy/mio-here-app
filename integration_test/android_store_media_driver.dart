import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 10),
  writeResponseOnFailure: true,
  responseDataCallback: (data) async {
    final folder = Directory(
      Platform.environment['MIOHERE_ANDROID_MEDIA_DIR'] ??
          'outputs/android-card-store-media',
    );
    await folder.create(recursive: true);
    final manifest = <Map<String, Object>>[];
    for (final entry in data?['screenshots'] as List<dynamic>? ?? []) {
      final item = Map<String, dynamic>.from(entry as Map);
      final name = item['screenshotName'] as String;
      if (!RegExp(
        r'^0[1-4]-(device|tags|channel|settings)-(en|fi)$',
      ).hasMatch(name)) {
        throw StateError('Unexpected media name');
      }
      final bytes = Uint8List.fromList(List<int>.from(item['bytes'] as List));
      if (bytes.length < 24 ||
          bytes.take(8).join(',') != '137,80,78,71,13,10,26,10') {
        throw StateError('Invalid PNG');
      }
      final header = ByteData.sublistView(bytes);
      await File('${folder.path}/$name.png').writeAsBytes(bytes);
      manifest.add({
        'name': name,
        'width': header.getUint32(16),
        'height': header.getUint32(20),
        'bytes': bytes.length,
      });
    }
    await File('${folder.path}/manifest.json').writeAsString(
      jsonEncode({
        'platform': 'Android',
        'source':
            'actual Flutter Android rendering with isolated presentation fixtures',
        'device': 'MioHere Card',
        'hardware_test': false,
        'images': manifest,
      }),
    );
    if (manifest.length != 8) {
      throw StateError('Expected eight Android screenshots');
    }
  },
);
