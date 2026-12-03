import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const companyName = 'MioHere Oy';
const companyBusinessId = '3671407-2';
const appCopyright = '© 2026 MioHere Oy';

void registerBundledLicenses() {
  LicenseRegistry.addLicense(() async* {
    for (final entry in {
      'MioHere App — MIT': 'LICENSE',
      'MioHere project notices': 'NOTICE',
      'Animal Island UI': 'third_party/animal-island-ui-LICENSE',
      'Naive Icons': 'third_party/naive-icons-LICENSE',
      'Noto Sans SC': 'assets/fonts/NotoSansSC-OFL.txt',
      'Nunito': 'assets/fonts/OFL-Nunito.txt',
      'OpenStreetMap data — attribution': 'assets/maps/NOTICE.txt',
      'OpenStreetMap data — ODbL 1.0': 'assets/legal/ODbL-1.0.txt',
      'SQLite native engine': 'assets/legal/SQLite.txt',
      'Unicode Emoji and CLDR data — Unicode License v3':
          'assets/legal/Unicode-3.0.txt',
    }.entries) {
      yield LicenseEntryWithLineBreaks([
        entry.key,
      ], await rootBundle.loadString(entry.value));
    }
    final tmap = await Future.wait(
      [
        'third_party/tmap/COPYRIGHT',
        'third_party/tmap/NOTICE.md',
        'third_party/tmap/LICENSE',
        'third_party/tmap/THIRD_PARTY_NOTICES.md',
      ].map(rootBundle.loadString),
    );
    yield LicenseEntryWithLineBreaks(['TMAP SDK 0.2.0'], tmap.join('\n\n'));
    final native =
        jsonDecode(
              await rootBundle.loadString(
                defaultTargetPlatform == TargetPlatform.iOS
                    ? 'assets/legal/ios-notices.json'
                    : 'assets/legal/android-notices.json',
              ),
            )
            as List;
    for (final item in native) {
      yield LicenseEntryWithLineBreaks([
        item['name'] as String,
      ], item['text'] as String);
    }
  });
}

class ComponentLicense {
  const ComponentLicense(this.name, this.notices);
  final String name;
  final List<String> notices;
  bool matches(String query) => ('$name\n${notices.join('\n')}')
      .toLowerCase()
      .contains(query.trim().toLowerCase());
}

Future<List<ComponentLicense>> loadComponentLicenses() async {
  final result = <String, Set<String>>{};
  await for (final entry in LicenseRegistry.licenses) {
    final text = entry.paragraphs.map((p) => p.text).join('\n\n');
    for (final package in entry.packages) {
      (result[package] ??= <String>{}).add(text);
    }
  }
  final names = result.keys.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [
    for (final name in names) ComponentLicense(name, result[name]!.toList()),
  ];
}
