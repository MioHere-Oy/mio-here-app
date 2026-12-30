# MioHere App

[Development](docs/development.md) · [Architecture](docs/architecture.md) · [Security](SECURITY.md)

MioHere is a Bluetooth companion for interest-based LoRa radio channels. Devices listening to the same Tag exchange short messages without accounts or membership approval. Everyday radio traffic works without internet access.

Maintained by **MioHere Oy**. Original software is released under the [MIT License](LICENSE). Dependencies, artwork and map data retain the terms recorded in [NOTICE](NOTICE) and [third-party notices](THIRD_PARTY_NOTICES.md).

## Features

- **Tag channels:** interests, conversations and unread counts share one Tags page. Listening and advertising are separate choices. The App shows a local count of recently heard peers, rather than a membership roster.
- **Text and emoji:** 120-byte Tag messages and native MeshCore private text (up to 160 UTF-8 bytes), identified by Node ID. No editable social profiles, images or voice clips.
- **Private chats:** open heard nodes from a channel Messages page or tap a message avatar. Conversations retain their first source Tag and locally editable memo labels. Native MeshCore ACKs distinguish radio receipt from sending, timeout or rejection; device receipt is not a read receipt.
- **Local ignores:** open Ignore sender in a node's details, with preset reasons and custom notes; Settings provides reason editing and removal across all local Tag channels.
- **Institution feeds:** review signed identities and descriptions, follow institutions, search/collapse categories and display only followed, verified announcements. Imported bare public keys receive explicitly unverified local labels.
- **Offline maps:** a native TMAP reader renders a single-file map, POIs and offline search. The bundled sample covers Helsinki, with 2,925 named places and Finnish/Swedish name aliases; other regions can be imported.
- **Tag heatmap:** optional approximate-area contributions, 1 km or coarser, off by default. No individual position markers, tracks or location-sharing channel.
- **Device management:** battery percentage/voltage, no-PIN pairing, unpairing, server-delivered BLE OTA and encrypted recovery-credential import/export. Online authorization recovery requires a separately deployed service and is not enabled in the current public configuration.
- **Demo mode:** Settings opens an isolated, clearly labelled simulation with channel/private replies and delivery states. Demo data is discarded on exit; actual Bluetooth, LoRa and OTA still require hardware. See [demo behavior and review limits](docs/demo-mode.md).
- **Business settings:** forwarding hops, path-hash length, receive/retransmit timing, diagnostics, phone-time sync and restart. Air frequency, modulation and transmit power remain read-only.
- **Languages:** English and Finnish, saved locally. Original messages and user notes are not translated.

## Platform status

| Target | Scope |
| --- | --- |
| Android | Physical BLE, native TMAP and resident background-reception integration |
| iOS | Xcode 26.3 / iOS SDK 26.2 unsigned Release build and native TMAP simulator tests verified; signing and physical BLE/background acceptance remain separate gates |
| Keyboard T9 | Development only. After pairing, the exact hardware identity enables map transfer, publisher copying and single-message report review. |
| T9 | Physical test platform; current firmware advertises **MioHere T9** |
| MioHere Card | Firmware targets; T9 substitutes for Card interaction tests, not physical board acceptance |

The Card illustration is a product illustration. OTA still validates the radio's actual board identity.

## Keyboard T9 companion features

The keyboard radio and BLE-only T9 both advertise MioHere T9. The App
checks the connected hardware field before enabling the extra commands.
Connect once after each cold boot to supply time. Local radio history
does not synchronize back to the phone. Stopping a Tag while connected
releases the shared radio slot. A past phone exit is never replayed as a
deletion on a keyboard T9. If you stop listening while disconnected, also
remove the Tag on the T9 to stop its independent receiver.

- Map tools > Copy area to T9 transfers one region from a local TMAP
  package, with up to 32 named places. Zoom to level 14 for street detail.
- Open a subscribed institution and select Copy to T9 for a publisher.
  Remove the copy separately on the radio.
- After allowing a single received Tag message on the radio, use Device >
  Review a T9 report within 60 seconds. Submission requires separate
  confirmation and a configured reporting service.

See the [keyboard firmware guide](https://github.com/MioHere-Oy/mio-here-firmware/blob/codex/t9-keyboard/docs/t9-keyboard.md)
for controls and physical acceptance limits.

## Reception and privacy

Radio messages, saved conversations, subscriptions and offline TMAP browsing do not require internet. Downloading the institution directory or firmware, restoring device authorization and revoking a recovery credential require HTTPS access. Failed online requests keep saved data and provide retry guidance; already downloaded pending firmware updates can be installed offline. Recovery-file import/export remains local.

Android uses a connected-device foreground service while the App remains resident. Removing/force-stopping the task, a terminated or frozen process, or Bluetooth loss stops reception. The radio has no business-message inbox: reconnecting does not retrieve missed messages. Already-saved phone history remains.

Tag channels are public interest channels. Compatible, validly issued same-Tag listeners can receive without first advertising. Issuance-backed firmware transport protects Tag text on the air; this is not an invitation-only confidential group. See [security boundaries](docs/security-model.md).

## Build

Use Flutter compatible with the Dart constraint in `pubspec.yaml`, an Android SDK and a JDK supported by the Android Gradle plugin. TMAP is vendored; a normal App build needs no private sibling checkout.

Install Git LFS before cloning, then run `git lfs pull` if the bundled `.tmap` map has not been downloaded. Large map assets use LFS; GitHub source ZIP downloads alone do not provide a complete build checkout.

```sh
flutter pub get --enforce-lockfile
flutter analyze
flutter test
dart run tool/check_translations.dart
flutter build apk --debug
```

Unconfigured builds can open local pages. Server features need explicit public configuration; protected radio business also needs valid issuance. Copy `config/development.example.json` to ignored `config/development.local.json`, replace the example values, then build:

```sh
flutter build apk --debug --dart-define-from-file=config/development.local.json
```

Only HTTPS URLs, issuer **public** keys and an optional public development CA belong in this file. Never embed signing keys, device/network seeds, recovery credentials or passwords. Debug CA overrides are restricted to loopback hosts. [Development setup](docs/development.md) covers the disposable directory and optional external recovery backend.

## Updates and recovery

Device → Check firmware update downloads a board-specific application ZIP from the configured HTTPS server, validates its digest, version, bounds and structure, installs over BLE DFU and confirms identity/version after reconnecting. Bootloader/SoftDevice updates are rejected. Package hashes provide integrity, not a publisher signature.

Normal updates preserve issuance. If another firmware erased the reserved material, a configured recovery service can restore authorization using the App's device-authorized credential. Settings → Device recovery credentials supports encrypted export/import; phone history is not restored. Some interrupted DFU cases require USB recovery. See [update and recovery behavior](docs/recovery-and-updates.md).

## Release signing

Configure a private `android/key.properties`, or point `MIOHERE_ANDROID_KEY_PROPERTIES` to a private file outside the checkout; see `android/key.properties.example`. Release builds require that configuration and never fall back to the debug key. The existing OS application ID remains stable to preserve local updates; forks should use their own package/signing identity.

Build the configured Android bundle with
`flutter build appbundle --release --dart-define-from-file=config/public-services.json`.
This public file enables the deployed HTTPS OTA service, institution directory
and content-report service. Reports require an explicit selection preview and
confirmation. MioHere Oy retains submitted reports for up to 30 days;
administrators can delete them earlier. Local ignore controls remain available
without internet. See the [privacy policy](https://www.miohere.com/privacy).
The official directory currently has no approved institution packages, so its
issuer-anchor map is intentionally empty; imported identities remain subject to
normal signature checks and do not gain an issuer badge from a test key.
Device recovery service configuration is pending. TEST integration endpoints and
test issuer anchors are excluded from this configuration.

## Source layout

| Path | Responsibility |
| --- | --- |
| `lib/application`, `lib/domain` | Business state and persistence policy |
| `lib/protocol`, `lib/platform` | Formats, BLE, HTTPS, native storage and OTA validation |
| `lib/ui`, `lib/l10n` | Flutter UI and localization |
| `android`, `ios` | Native integration |
| `assets/maps`, `third_party` | Public sample data, TMAP and upstream notices |
| `scripts`, `tool`, `test` | Reproducible tools and synthetic tests |

Hardware designs, manufacturing documents, real credentials, internal reports, test screenshots and logs are excluded from public source. Run `python scripts/check_public_tree.py` before submission and follow [CONTRIBUTING](CONTRIBUTING.md).

## Acknowledgements

MioHere uses MeshCore transport through its firmware, [TMAP](https://github.com/vicliu624/tmap) under MIT, Animal Island UI design references, Naive Icons, Flutter, SQLite and OpenStreetMap data. OSM-derived databases remain under ODbL; fonts and native dependencies retain their own licenses. The App includes a searchable offline notices page.
