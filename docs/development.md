# Development

## Prerequisites and tests

Install Flutter matching `pubspec.yaml`, Android SDK/NDK and a compatible JDK.
Use `flutter pub get`, `flutter analyze`, `flutter test` and
`dart run tool/check_translations.dart` from the repository root. Tests include
bounded protocol parsing, business flows, recovery encryption, layout scaling,
language coverage, failed writes and OTA validation. Generated synthetic recovery
fixtures live in ignored `.dart_tool/test-artifacts/recovery`.

The public subscription signer snapshot is in `scripts/subscription_material.py`,
with source/hash provenance beside it. Interop tests use this local snapshot;
they do not require a sibling private checkout. To opt into validation of actual
firmware ZIPs, set `MIOHERE_FIRMWARE_BUILD_ROOT` to a directory containing all three
PlatformIO environment build folders. That integration test is explicitly skipped
when unset and fails for missing artifacts when requested.

Python utilities use Python 3.12+; recovery crypto tests require `cryptography`
with Argon2id support. Install the versions in `scripts/requirements-dev.txt`.

```sh
python scripts/test_recovery_service.py
python scripts/test_recovery_interop.py
python scripts/check_public_tree.py
```

Run the Dart tests first to generate the synthetic interop fixtures. The test-only
TLS key/certificate under `test/fixtures` are public, disposable test fixtures;
they are never the local directory server's live key or a production CA.

## Disposable HTTPS directory

```sh
python scripts/subscription_lab.py prepare
python scripts/subscription_lab.py serve
```

The default lab lives under ignored `.dart_tool/subscriptions-lab`. Set
`MIOHERE_LAB_DIR` to a **fresh development directory outside the checkout** to
place it elsewhere. Preparation creates demonstration identities and TLS material;
never use a production vault or an existing operational lab as its target.

For an Android device connected through ADB:

```sh
adb reverse tcp:8443 tcp:8443
flutter run --dart-define-from-file=.dart_tool/subscriptions-lab/defines.json
```

Use the generated defines path under your chosen lab directory if overridden.
The generated configuration contains public trust data; private signing/TLS keys
stay under the lab's private directory and must not be committed.

`publish_firmware_lab.py` accepts normal board-labelled application packages and
updates the existing lab catalog. It does not initialize or replace issuer keys.

## Optional recovery backend

The directory works without an issuance vault. To enable recovery, supply an
external issuer CLI using `MIOHERE_ISSUER_CLI` and pass `--recovery-vault` with a
private directory outside the checkout. The adapter expects the documented
proof/ownership/restoration commands of the maintained issuer implementation.
The issuer executable and operational database are not bundled here.

The optional `test_recovery_https.py` requires that external CLI and an existing
development lab CA; it creates a disposable synthetic vault and never writes to
an operational issuer vault. The default unit suite uses a fake backend instead.

## Optional map regeneration

Normal App builds consume `assets/maps/helsinki.tmap`. Regeneration is optional:
`prepare_helsinki_map.py --pbf PATH_TO_HELSINKI_OSM_PBF` reads a verified public
OSM extract and creates a raster/POI producer manifest under ignored
`.dart_tool/helsinki-tmap`. It reconstructs coastal land from directed OSM
coastlines; all source roads/paths are included in native tiles. The bounded
JSON overview omits unnamed footpaths to fit its separate feature limit. Requires
Python osmium, shapely, Pillow and numpy. Input checksums and coverage are recorded
in `assets/maps/helsinki.SOURCE.json`. The adapter in
`scripts/tmap_producer` requires an explicit external Trail Mate Center checkout
via `-p:CenterRoot=...`; it is not an implicit normal-build dependency.

Keep OSM attribution, ODbL and source timestamps with generated data. Do not add
private GPS traces, map-server credentials or internal source directories.

## Deployed-service acceptance

After public DNS and trusted TLS are ready, set `MIOHERE_SERVICE_CONFIG_FILE` to
an external JSON file containing the public release configuration keys. Run
`flutter test test/deployed_services_test.dart` to check the actual App HTTPS
catalog/package validators and institution signatures against deployed services.
The checks reject redirects, wrong-board packages and missing usable verified
subscriptions. They do not write to radios or recovery credentials.

OTA can be accepted first with
`flutter test test/deployed_services_test.dart --plain-name "deployed HTTPS catalog"`.
Keep actual BLE installation/reconnection/version acceptance separate: successful
HTTP/package checks alone do not prove a radio update. Without configuration,
these optional tests are explicitly skipped, never reported as deployed success.

## Android signing

Debug builds use the Android debug key. Release builds require the private
properties file described in the README. No release keystore or password is
provided. Test source compilation separately from any official signing or store upload.

Run store builds through `flutter build appbundle --release` with the private
signing configuration. After tests or a standalone Gradle inventory task, allow
Flutter's package/plugin preparation to run; a stale debug registrant can refer
to the integration-test plugin which is absent from release compilation. Do not
hand-edit or publish the generated plugin registrant as a workaround.
