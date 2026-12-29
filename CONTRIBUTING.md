# Contributing to Mammoth

Contributions are welcome! Please read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) before making non-trivial changes, and keep Mammoth's core principles in mind:

1. **Spartan settings**: Avoid adding configuration knobs unless strictly necessary for privacy or core functionality.
2. **Cross-platform purity**: Prefer pure-Dart implementations (like `ExifStripper`, `LinkSanitizer`, and `AppLocalizations`) so Android, iOS, Linux, macOS, and Web behave identically.
3. **Multi-account & multi-server first**: New features interacting with Mastodon or Amic should accept optional `clientFactory` / `amicClientFactory` overrides for testing and work cleanly when multiple accounts are connected.
4. **Localization**: Add user-facing strings to all 5 locales (`en`, `ru`, `de`, `es`, `ca`) in `lib/l10n/app_localizations.dart`.
5. **Tests**: Include unit tests for models/clients/utilities and widget tests (using `MockClient` and `SharedPreferences.setMockInitialValues`) for new UI flows.
6. **Pre-commit hook & quality gates**: Enable the repository's pre-commit hook (runs `git diff --check`, `dart format`, `dart fix --dry-run`, `dart analyze --fatal-infos --fatal-warnings`, `flutter analyze --fatal-infos --fatal-warnings`, and `flutter test`):
   ```bash
   git config core.hooksPath .githooks
   ```
   Or run the checks manually before opening a pull request:
   ```bash
   dart format --output=none --set-exit-if-changed lib test
   dart fix --dry-run
   dart analyze --fatal-infos --fatal-warnings
   flutter analyze --fatal-infos --fatal-warnings
   flutter test
   ```
7. **Changelog**: Add user-visible changes under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md).
