# Third-party notices

The root MIT license covers original MioHere software, not ownership of every
dependency or database. Preserve the following licenses and copyright notices.

| Component | Terms / source |
| --- | --- |
| TMAP SDK | MIT; `third_party/tmap/LICENSE`, COPYRIGHT, NOTICE.md and THIRD_PARTY_NOTICES.md; [upstream](https://github.com/vicliu624/tmap) |
| Animal Island UI references | MIT; `third_party/animal-island-ui-LICENSE` |
| Naive Icons | Retained in `third_party/naive-icons-LICENSE` |
| Nunito / Noto Sans SC | OFL; license files under `assets/fonts` |
| OpenStreetMap-derived sample database | ODbL1.0 and attribution; `assets/maps/NOTICE.txt`, `assets/legal/ODbL-1.0.txt` |
| SQLite native engine | Public-domain dedication in `assets/legal/SQLite.txt`; bindings retain separate licenses |
| Flutter/Dart packages | Resolved package licenses exposed through Flutter's LicenseRegistry |
| Android native dependencies | Full notices in `assets/legal/android-notices.json`; provenance in SOURCE.json |
| Gradle wrapper | Apache-2.0; [Gradle](https://github.com/gradle/gradle/blob/master/LICENSE) |

The App's offline searchable notices page combines these records. Regenerate the
Android inventory with `scripts/legal_inventory.gradle` and
`scripts/prepare_legal_notices.py` when changing native dependencies.

Map/database terms remain separate from reader code. No private GPS history is
included. MioHere branding identifies this project; forks must not claim official
endorsement. Native iOS binary dependency acceptance is separate from Android's inventory.

The emoji avatar catalog derives from Unicode Emoji 17.0 `emoji-test.txt` and
CLDR 47 Finnish annotations. It selects fully qualified sequences introduced by
Emoji 14.0 or earlier, without skin-tone duplicates. Unicode data is covered by
the Unicode License v3 in `assets/legal/Unicode-3.0.txt`; copyright Unicode, Inc.
Pinned input hashes and the append-only initial IDs are recorded in
`scripts/build_node_avatars.py`. Glyph artwork is supplied by the device font.
