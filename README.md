<p align="center">
  <img src="stuff/logo.png" alt="Mammoth Logo" width="180" />
</p>

<h1 align="center">Mammoth</h1>

<p align="center">
  <strong>A spartan, privacy-first ActivityPub &amp; Amic client built with Flutter.</strong>
</p>

<p align="center">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-59C98E.svg" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/platforms-Android%20%7C%20iOS%20%7C%20Linux%20%7C%20macOS%20%7C%20Web-4CA6D9.svg" alt="Platforms" />
  <img src="https://img.shields.io/badge/ActivityPub-Mastodon%20%2B%20Amic-E89A3C.svg" alt="ActivityPub" />
</p>

---

> **Note:** This is an opinionated ActivityPub client. It has very few options. If you want to propose some change, please start an issue, but be ready it won’t be implemented.

## Philosophy

Mammoth is an opinionated ActivityPub client focused on two things: **legible, collapsible conversation threads** and **spartan privacy defaults**. No bloated 40-page settings trees — just clean reading, multi-account federation, and full support for [Amic](https://amic.oeditus.com).

## Features

- **Nested Collapsible Thread Visualization**
  - Reconstructs full reply trees from Mastodon `/api/v1/statuses/:id/context` (`ancestors` + focal status + `descendants`) with orphan and cycle protection.
  - Depth-colored vertical indentation rails on the left — tap any rail or the top-right `^` / `v` chevron to collapse or expand a branch.
  - Collapsed branches show a compact hidden-reply count banner; toolbar controls allow collapsing or expanding all branches at once.
  - `In reply to` branch headers, link preview cards, media grids with `ALT` indicators, CW/spoiler toggles, and a sticky bottom quick-reply bar.
- **Multi-Account Support**
  - Seamlessly switch between multiple Mastodon-API and Amic accounts.
  - Built-in presets for **Mastodon.social**, **Mastodon.ml**, **Infosec.exchange**, and **Amic** (`amic.oeditus.com`), plus any custom ActivityPub instance.
  - Supports OAuth2 browser sign-in, Personal Access Tokens, and read-only public browsing.
- **Full Amic Integration (`amic.oeditus.com`)**
  - First-class Amic accounts (`/v1/auth/login`, `/v1/auth/register`, `/v1/me`, `/v1/me/notes`, `/v1/me/follow`).
  - **Discover**: Suggestions, echo-chamber-breaking Bridges, and Reciprocal recommendations with subject & language filters.
  - **Graph**: Interactive 2-hop Fediverse neighborhood visualization with cluster/topic/inclination inspection.
  - **Search & Why-Not**: Indexed actor search, polite crawl queue, Why-Not diagnostics, and corpus summary.
  - **Curated & History**: Approved suggestions with personal notes and portable `amic-approved-suggestions/1` JSON export/import, history/bookmarks, and Fediverse OAuth sync.
- **Spartan Privacy Settings** (enabled by default, nothing else)
  1. **Sanitize links** — strips `utm_*`, `fbclid`, `gclid`, `yclid`, `si`, `igsh`, `ref`, `mc_*`, `msclkid`, `twclid`, etc. on both incoming taps/copies/shares and outgoing posts/notes.
  2. **Strip EXIF from uploaded photos** — pure-Dart, cross-platform lossless metadata stripper removing JPEG (`APP1`/`APP12`/`APP13`/`COM`), PNG (`eXIf`/`tEXt`/`iTXt`/`zTXt`/`tIME`), and WebP (`EXIF`/`XMP `) metadata before upload.

## Project Structure

```text
lib/
├── main.dart                     # Application entry point
├── app.dart                      # Root MaterialApp
├── theme/mammoth_theme.dart      # Dark theme & thread rail color palette
├── core/
│   ├── link_sanitizer.dart       # Tracking parameter stripper (URLs & text)
│   ├── exif_stripper.dart        # Lossless JPEG / PNG / WebP EXIF stripper
│   ├── html_text_parser.dart     # ActivityPub HTML -> rich interactive TextSpans
│   └── time_formatter.dart       # Compact relative timestamps
├── models/                       # Account, Status, ThreadNode, SpartanSettings, Amic models
├── services/                     # MastodonClient, AmicClient, StorageService
├── state/app_state.dart          # Multi-account & settings ChangeNotifier
├── widgets/                      # ThreadTreeView, ThreadPostTile, PostBody, AccountSwitcherSheet
└── screens/                      # HomeShell, Timeline, Thread, Compose, AmicHub, AddAccount, Settings
```

## Getting Started

### Prerequisites

- Flutter `3.50+` (Dart `3.14+`), e.g. via [`mise`](https://mise.jdx.dev/):
  ```bash
  mise use -g flutter@stable
  ```

### Run & Test

```bash
# Install dependencies
flutter pub get

# Static analysis
flutter analyze

# Run unit & widget tests
flutter test

# Run locally
flutter run -d linux      # Linux desktop
flutter run -d chrome     # Web
flutter run -d macos      # macOS
flutter run               # Connected Android / iOS device
```

## License

Licensed under the [MIT License](LICENSE).
