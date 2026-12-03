# Contributing

Enable the repository's pre-commit guard after cloning:
`git config core.hooksPath .githooks`. It checks the public file surface before a
commit; CI repeats the check. Neither replaces human review of new binary assets.

Use focused changes with tests for behavior and failure paths. Run
`flutter analyze`, `flutter test`, `dart run tool/check_translations.dart` and
`python scripts/check_public_tree.py`. Check narrow screens and large text in
English and Finnish for UI changes. Explain the trigger, resulting behavior and
validation in a pull request.

Edit reviewed Finnish text in `lib/l10n/fi.json`, refresh active keys with
`dart run tool/check_translations.dart --write-keys`, and regenerate runtime
constants with `python tool/build_translations.py`. Format the generated Dart
file; do not maintain a second, hand-edited runtime dictionary.

Keep wire compatibility and board/application bounds explicit. Do not expose
ordinary radio retuning, cache missed business messages or turn Tag channels
into membership groups as an incidental change. Do not log secrets or credential
payloads. Use only synthetic fixtures in public tests.

Hardware designs, internal reports, screenshots/logs from real users, private
keys, recovery files and issuer data are excluded. Do not force-add ignored
material. Keep local service configuration and signing files private. Third-party
notices must remain intact when dependencies change.

Agent instructions/configuration such as AGENTS.md, agent.md, CLAUDE.md,
GEMINI.md, SKILL.md, Copilot instructions and local agent directories stay local.
Ignore rules and the release guard exclude them from public source.

Contributions to original MioHere software are submitted under MIT. Include only
material you have permission to contribute; retain other authors' notices.
