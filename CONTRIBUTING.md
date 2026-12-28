# Contributing to Mammoth

Contributions are welcome! Please keep Mammoth's core principles in mind:

1. **Spartan settings**: Avoid adding configuration knobs unless strictly necessary for privacy or core functionality.
2. **Cross-platform purity**: Prefer pure-Dart implementations (like `ExifStripper` and `LinkSanitizer`) so Android, iOS, Linux, macOS, and Web behave identically.
3. **Quality gates**: Before opening a pull request, verify:
   ```bash
   dart format --output=none --set-exit-if-changed lib test
   flutter analyze
   flutter test
   ```
4. **Changelog**: Add user-visible changes under `[Unreleased]` in [CHANGELOG.md](CHANGELOG.md).
