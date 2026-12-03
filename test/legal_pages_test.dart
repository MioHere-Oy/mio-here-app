import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:miohere_app/platform/legal.dart';
import 'package:miohere_app/ui/legal_pages.dart';
import 'package:miohere_app/ui/privacy_page.dart';

void main() {
  test(
    'iOS offline notices cover the locked Pods and preserve full licenses',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        registerBundledLicenses();
        final entries = await loadComponentLicenses();
        final nordic = entries.singleWhere(
          (e) => e.name == 'iOS — NordicDFU 4.17.0',
        );
        expect(nordic.notices.join('\n'), contains('Nordic Semiconductor'));
        expect(
          nordic.notices.join('\n'),
          contains('THIS SOFTWARE IS PROVIDED'),
        );
        final integration = entries.singleWhere(
          (e) => e.name.startsWith('iOS — integration_test '),
        );
        expect(
          integration.notices.join('\n'),
          contains('Copyright 2014 The Flutter Authors'),
        );
        expect(
          integration.notices.join('\n'),
          contains('Neither the name of Google Inc.'),
        );
        expect(entries.where((e) => e.name.startsWith('Android — ')), isEmpty);
        final source =
            jsonDecode(
                  File(
                    'assets/legal/ios-notices.SOURCE.json',
                  ).readAsStringSync(),
                )
                as Map;
        expect(source['components'], (source['pod_versions'] as Map).length);
        expect(source['components'], 16);
        expect(
          source['output_sha256'],
          sha256
              .convert(File('assets/legal/ios-notices.json').readAsBytesSync())
              .toString(),
        );
        expect(
          source['podfile_lock_sha256'],
          sha256.convert(File('ios/Podfile.lock').readAsBytesSync()).toString(),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  testWidgets(
    'Privacy summary and full policy address work without a network',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: PrivacyPage()));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('This summary is available offline'),
        findsOneWidget,
      );
      expect(find.text('hello@miohere.com'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text(privacyPolicyUrl),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text(privacyPolicyUrl), findsOneWidget);
      expect(find.text('Read full privacy policy online'), findsOneWidget);
    },
  );
  test(
    'Bundled TMAP entry uses the owner-authorized MIT grant and notices',
    () async {
      registerBundledLicenses();
      final entry = await LicenseRegistry.licenses.firstWhere(
        (entry) => entry.packages.contains('TMAP SDK 0.2.0'),
      );
      final body = entry.paragraphs
          .map((paragraph) => paragraph.text)
          .join('\n');
      expect(body, contains('MIT License'));
      expect(body, contains('Liu Weikai (Vic Liu)'));
      expect(body, contains('Howard Hinnant'));
      expect(body, isNot(contains('GNU AFFERO GENERAL PUBLIC LICENSE')));
    },
  );
  testWidgets('About shows company copyright and actual package version', (
    tester,
  ) async {
    PackageInfo.setMockInitialValues(
      appName: 'MioHere',
      packageName: 'org.ihere.ihere_app',
      version: '0.5.2',
      buildNumber: '7',
      buildSignature: '',
    );
    await tester.pumpWidget(const MaterialApp(home: AboutMioHerePage()));
    await tester.pumpAndSettle();
    expect(find.text(appCopyright), findsOneWidget);
    expect(find.text('Version 0.5.2 (7)'), findsOneWidget);
    expect(find.textContaining(companyBusinessId), findsOneWidget);
    expect(find.text('Licenses & notices'), findsOneWidget);
  });
  testWidgets('License search matches body and opens complete offline text', (
    tester,
  ) async {
    const body = 'MIT License\nTerms preserved\nLast license paragraph';
    await tester.pumpWidget(
      MaterialApp(
        home: LicensesAndNoticesPage(
          loader: () async => const [
            ComponentLicense('TMAP', ['Copyright original author', body]),
            ComponentLicense('Other', ['Apache License 2.0']),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'MIT');
    await tester.pumpAndSettle();
    expect(find.text('TMAP'), findsOneWidget);
    expect(find.text('Other'), findsNothing);
    await tester.tap(find.text('TMAP'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Last license paragraph'), findsOneWidget);
    expect(find.textContaining('Copyright original author'), findsOneWidget);
  });
  test(
    'Native notices include resolved dependencies and full upstream notices',
    () {
      final native =
          jsonDecode(
                File('assets/legal/android-notices.json').readAsStringSync(),
              )
              as List;
      expect(native.length, 142);
      final nordic = native.singleWhere(
        (e) => (e['name'] as String).contains('no.nordicsemi.android:dfu'),
      );
      expect(
        nordic['text'],
        contains('Copyright (c) 2018, Nordic Semiconductor'),
      );
      expect(nordic['text'], contains('IN NO EVENT'));
      expect(
        native.any(
          (e) =>
              (e['name'] as String).contains('Google') ||
              (e['name'] as String).contains('com.google.android.gms'),
        ),
        isTrue,
      );
      expect(
        File('assets/legal/ODbL-1.0.txt').readAsStringSync(),
        contains('10.0 General'),
      );
    },
  );
}
