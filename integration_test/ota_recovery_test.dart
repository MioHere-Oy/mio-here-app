import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:miohere_app/platform/firmware_transfer.dart';
import 'package:miohere_app/platform/companion.dart';
import 'package:miohere_app/protocol/firmware.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'recover known T9 DFU and verify original identity',
    (tester) async {
      const id = String.fromEnvironment('RADIO_ID');
      const path = String.fromEnvironment('OTA_PATH');
      const key = String.fromEnvironment('RADIO_KEY');
      expect(id, isNotEmpty);
      expect(path, isNotEmpty);
      expect(key, isNotEmpty);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(child: Text('Engineering OTA recovery in progress')),
          ),
        ),
      );
      final image = FirmwareImage.parse(await File(path).readAsBytes());
      image.checkHardware('MioHere T9');
      await tester.runAsync(() async {
        await NordicFirmwareTransfer().upload(id, image, (p, s) {
          // ignore: avoid_print
          print('OTA-INTEGRATION $p $s');
        });
        final radio = Companion();
        try {
          await radio.reconnectAfterUpdate(id);
          expect(radio.updateTarget?.publicKey, key);
          expect(radio.hardware, 'MioHere T9');
          await radio.readBattery();
          expect(radio.batteryMillivolts, greaterThan(0));
        } finally {
          await radio.disconnect();
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
