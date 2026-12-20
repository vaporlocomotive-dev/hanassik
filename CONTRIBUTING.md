# Contributing to Hanassik

Thank you for your interest in contributing to Hanassik (`하나씩`).

## Before Opening an Issue

- Search existing issues and pull requests first to avoid duplicates.
- Reproduce the behavior on the latest `main` branch when possible.
- Never include real passwords, credentials, personal identifiers, or private customer data in issues, screenshots, logs, or sample backups.
- For security vulnerabilities, do not open a public issue—follow [SECURITY.md](SECURITY.md) instead.

## Development Setup

Hanassik pins its toolchain in `mise.toml`. Set up and verify locally with:

```sh
mise install
mise run install
mise run check
```

`mise run check` runs the core local validation gates:

```sh
dart format --set-exit-if-changed lib test
flutter analyze
flutter test
```

For web or Android verification:

```sh
# Production web build smoke check (enforces web/index.html CSP)
flutter build web
python3 -m http.server 3000 --bind 127.0.0.1 --directory build/web

# Android smoke check (requires Android SDK setup via mise run android:sdk:install)
mise run build:android:debug
mise run dev
```

## Project Guardrails

Please read [.agents/AGENTS.md](.agents/AGENTS.md) before making larger changes. Key principles:

- **Android-first, local-first MVP**: Keep the current simple `ChangeNotifier` (`HanassikStore`) + `shared_preferences` architecture. Do not introduce state frameworks, databases, accounts, cloud sync, or backend services without prior discussion.
- **Pure Cupertino UI**: Use `package:flutter/cupertino.dart` widgets and paired `CupertinoDynamicColor` light/dark styles with brand green `#2F6B4F` (light) / `#78CDA2` (dark). Do not import `package:flutter/material.dart`.
- **Minimal dependencies**: Keep `pubspec.yaml` lean and justify any new package against the Android-first MVP scope.
- **Centralized limits & security boundaries**: Keep payload, attachment, backup, and JSON limits centralized in `HanassikStore`, and preserve Android backup/cleartext restrictions, CSP rules, and picker-cache path-boundary guards.

## Test Suites

Add or update tests matching the area you change:

- `test/store_test.dart`: core storage, recovery, budgets, image validation, and backup v2
- `test/operations_store_test.dart`: employee & IT asset register persistence and backup v2 compatibility
- `test/attachment_guard_test.dart`: filename sanitization, stream bounds, path-boundary/symlink guards, and `PickerCacheBridge`
- `test/widget_test.dart`: pure-Cupertino shell, templates, runs, attachments, previews, and Android backup flows
- `test/operations_widget_test.dart`: staff and IT asset UI workflows
- `test/troubleshooting_widget_test.dart`: timestamped troubleshooting log editor
- `test/helpdesk_templates_test.dart`: built-in IT helpdesk presets

## Pull Request Guidelines

- Keep pull requests focused, small, and easy to review.
- Follow the [Code of Conduct](CODE_OF_CONDUCT.md) and complete the pull request checklist.
- Ensure `dart format --set-exit-if-changed lib test`, `flutter analyze`, and `flutter test` pass cleanly.
- For UI layout changes, inspect the rendered screen on Android or via a local web smoke check.

## License

By contributing to Hanassik, you agree that your contributions will be licensed under the MIT License. See [LICENSE](LICENSE).
