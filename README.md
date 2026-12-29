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

Mammoth is an opinionated ActivityPub client focused on two things: **legible, collapsible conversation threads** and **spartan privacy defaults**. No bloated 40-page settings trees — just clean reading, multi-account federation, server-side power tools, and full support for [Amic](https://amic.oeditus.com).

- **[User Guide](docs/USER_GUIDE.md)** — How to use timelines, threads, notes, moderation, server tools, Amic, and local-first translation.
- **[End-to-End Encrypted DMs Guide](docs/E2EE_GUIDE.md)** — End-user guide to setting up E2EE direct messages, Safety Numbers, and key backups.
- **[Architecture & Developer Guide](docs/ARCHITECTURE.md)** — Codebase layout, state management, multi-server patterns, API clients, and testing conventions.
- **[FEP-e2ee-dm](docs/fep-e2ee-dm.md)** & **[Roadmap](docs/ROADMAP.md)** — End-to-End Encrypted Direct Messages specification (Tier 1) and future Tier 2 (Signal/MLS) roadmap.
- **[Contributing](CONTRIBUTING.md)** & **[Changelog](CHANGELOG.md)**.

## Features

- **Nested Collapsible Thread Visualization**
  - Reconstructs full reply trees from Mastodon `/api/v1/statuses/:id/context` (`ancestors` + focal status + `descendants`) with orphan and cycle protection.
  - Monochrome B&W (default), depth-colored, or hidden vertical indentation rails — tap any rail or the top-right `^` / `v` chevron to collapse or expand a branch.
  - Exact focal-post scroll anchoring using `CustomScrollView` center slivers, plus anchored timeline loading and device-local idle read-block collapsing.
  - Link preview cards, zoomable image viewer with clickable `ALT` descriptions, CW/spoiler toggles, and local-first toot translation (LibreTranslate / Ollama / Instance).
- **Multi-Account Unified Feed & Profiles**
  - Seamlessly connect multiple Mastodon-API and Amic accounts (`mastodon.social`, `mastodon.ml`, `infosec.exchange`, `amic.oeditus.com`, or any custom instance) via OAuth2, Personal Access Token, or read-only browsing.
  - **Multi-server user notes**: view and edit private personal notes for any user across **all connected Mastodon servers and Amic** directly in their profile.
  - **Multi-server moderation**: view active mute/block status across all connected Mastodon servers in user profiles and mute/unmute (with duration) or block/unblock on any connected server.
  - **Modern composer**: remembers your last chosen post visibility with a styled icon+description picker, supports clipboard image paste, EXIF stripping, link sanitization, and server-side post scheduling.
- **Server-Side Tools Tab**
  - **Bookmarks** & **Fediverse Search** (posts, accounts, hashtags, ActivityPub URL resolution).
  - Dedicated screens for **Filters (stop-words)** (`/api/v2/filters`, honored in timelines & post bodies), **Lists** (CRUD, members & timelines), **Followed Hashtags** (follow/unfollow & tag timelines), **Moderation** (mutes, blocks, domain blocks), **Favourites**, **Follow Requests**, **Scheduled Posts**, **Server Announcements**, and **Trending** (tags, posts, links).
- **Full Amic Integration (`amic.oeditus.com`)**
  - First-class Amic accounts (`/v1/auth/login`, `/v1/auth/register`, `/v1/me`, `/v1/me/notes`, `/v1/me/follow`).
  - **Discover** (Suggestions, Bridges, Reciprocal), **Graph** (2-hop neighborhood), **Search & Why-Not**, and **Curated & History** (approved notes, JSON export/import, bookmarks, sync).
- **Spartan Privacy & Localization**
  - **Sanitize links** (enabled by default) — strips `utm_*`, `fbclid`, `gclid`, `yclid`, `si`, `igsh`, `ref`, `mc_*`, `msclkid`, `twclid`, etc. on incoming and outgoing links.
  - **Strip EXIF from uploaded photos** (enabled by default) — pure-Dart lossless stripper for JPEG, PNG, and WebP.
  - **5 UI languages**: English, Русский, Deutsch, Castellano, and Català.
  - **Android notifications & GitHub Releases auto-update**.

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

# Format check
dart format --output=none --set-exit-if-changed lib test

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
