# Changelog

All notable changes to **Mammoth** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Multi-platform Flutter application targeting Android, iOS, Linux, macOS, and Web.
- Nested, depth-colored, collapsible/expandable **Thread Visualization** (`ThreadTreeView`, `ThreadPostTile`, `buildThreadTree`) with:
  - Depth-colored vertical indentation rails (tappable to collapse/expand branches)
  - Per-branch `^`/`v` chevron toggles, hidden reply counter banners, and Collapse All / Expand All toolbar controls
  - `In reply to` branch headers, link preview cards, media grids, CW/spoiler toggles, and sticky quick-reply bar
  - Open any ActivityPub thread by URL + built-in interactive sample thread
- Multi-account management with quick presets for `mastodon.social`, `mastodon.ml`, `infosec.exchange`, and `amic.oeditus.com`, plus custom instances.
- Mastodon-compatible ActivityPub client (OAuth2, Personal Access Token, read-only public browse, Home/Local/Federated timelines, compose/reply, multipart media upload, favourite/boost/bookmark).
- Full **Amic** (`amic.oeditus.com`) support matching OpenAPI `0.1.0`:
  - Local auth (`amic_session` + `X-CSRF-Token`), profile, ActivityPub Notes, Follow/Unfollow
  - Suggestions, Bridges, Reciprocal discovery with subject & language filters
  - 2-hop neighborhood Graph visualization, Actor Search, Why-Not inspector, polite Crawl queue, and Corpus Summary
  - Approved suggestions curation (with personal notes & JSON export/import), History & Bookmarks, and Fediverse OAuth Sync
- Spartan privacy settings (only two toggles, both enabled by default):
  - **Sanitize links**: strips `utm_*`, `fbclid`, `gclid`, `yclid`, `si`, `igsh`, `ref`, and related tracking parameters on both incoming links and outgoing posts/notes.
  - **Strip EXIF from uploaded photos**: pure-Dart lossless EXIF/XMP/IPTC/comment metadata stripper for JPEG, PNG, and WebP.
- Comprehensive unit and widget test suite (`flutter test`) and zero-warning static analysis (`flutter analyze`).
