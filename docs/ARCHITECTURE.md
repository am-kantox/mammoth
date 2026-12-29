# Mammoth Architecture & Developer Guide

This document describes Mammoth’s codebase layout, core architectural patterns, API integrations, and testing conventions for contributors and maintainers.

---

## 1. Directory Layout

```text
lib/
├── main.dart                         # App bootstrap & platform init
├── app.dart                          # Root MaterialApp, theme & AppLocalizationsScope
├── theme/
│   └── mammoth_theme.dart            # MammothPalette ThemeExtension (dark/light, accent, rail styles)
├── l10n/
│   └── app_localizations.dart        # Zero-dependency localization table (en, ru, de, es, ca)
├── core/
│   ├── exif_stripper.dart            # Pure-Dart lossless JPEG/PNG/WebP metadata stripper
│   ├── html_text_parser.dart         # ActivityPub HTML -> Flutter InlineSpan tree & plain text
│   ├── link_sanitizer.dart           # Tracking parameter stripper (URLs & free text)
│   └── time_formatter.dart           # Compact relative timestamps
├── models/
│   ├── account.dart                  # Account, ServerKind (mastodon/amic), presets, URL normalizer
│   ├── amic_models.dart              # Amic OpenAPI 0.1.0 response/request models
│   ├── feed_thread_group.dart        # Timeline thread grouping & deduplication
│   ├── notification_item.dart        # Mastodon notification model
│   ├── server_tools.dart             # ServerFilter, UserList, FollowedTag, ScheduledStatus, Announcement, Trends
│   ├── settings.dart                 # SpartanSettings, Theme/ThreadLine/Translation enums, visibility normalizer
│   ├── status.dart                   # Status, StatusAccount, AccountProfile, AccountRelationship, FilterMatch
│   └── thread_node.dart              # Recursive thread tree builder with orphan & cycle protection
├── services/
│   ├── mastodon_client.dart          # Mastodon REST API v1/v2 client (OAuth2, timelines, filters, lists, etc.)
│   ├── amic_client.dart              # Amic API client (cookie session + X-CSRF-Token)
│   ├── storage_service.dart          # SharedPreferences persistence with corrupt-JSON recovery
│   ├── translation_service.dart      # Local-first LibreTranslate / Ollama + Mastodon instance fallback
│   ├── local_notification_service.dart
│   ├── clipboard_image_service.dart  # Conditional IO/Web clipboard image reader
│   └── update_service.dart           # GitHub Releases version check & Android APK installer
├── state/
│   ├── app_state.dart                # Central ChangeNotifier (accounts, activeAccount, SpartanSettings)
│   ├── feed_read_tracker.dart        # Device-local read tracking & idle collapse logic
│   └── notification_store.dart       # Multi-account notification polling, merging & read markers
├── widgets/
│   ├── post_body.dart                # HTML body, filter warning banner, CW toggle, media grid, preview card
│   ├── thread_tree_view.dart         # CustomScrollView center-sliver anchored nested thread view
│   ├── thread_post_tile.dart         # Individual post tile with vertical rails & action bar
│   ├── feed_thread_card.dart         # Grouped thread card for timelines
│   ├── image_viewer_dialog.dart      # Zoomable full-screen image viewer with ALT caption sheet
│   ├── translation_panel.dart        # Inline translation output & language picker
│   ├── account_switcher_sheet.dart   # Multi-account switcher & "Show in main feed" toggles
│   └── update_dialog.dart            # Release notes & update download dialog
└── screens/
    ├── home_shell.dart               # Root shell (Timeline / Notifications / Tools / Amic)
    ├── timeline_screen.dart          # Unified multi-account anchored timeline
    ├── thread_screen.dart            # Thread detail screen + sticky quick-reply bar
    ├── compose_screen.dart           # Post/reply composer (visibility memory, schedule, EXIF strip, Amic notes)
    ├── profile_screen.dart           # Profile header, multi-server notes & moderation, user posts
    ├── notifications_screen.dart     # Unified multi-account notifications
    ├── tools_screen.dart             # Tools tab (Bookmarks / Search / Server launcher)
    ├── amic_hub_screen.dart          # Amic Discover, Graph, Search & Why-Not, Curated & History
    ├── add_account_screen.dart       # OAuth2, PAT, guest browse, and Amic login/register
    ├── settings_screen.dart          # Spartan privacy, appearance, translation, updates
    └── tools/                        # Dedicated server-feature screens
        ├── filters_screen.dart       # Filters v2 (stop-words) CRUD
        ├── lists_screen.dart         # Lists CRUD, member management & list timelines
        ├── hashtags_screen.dart      # Followed hashtags & tag timelines
        ├── moderation_screen.dart    # Muted accounts, blocked accounts & domain blocks
        ├── favourites_screen.dart    # Multi-server favourites archive
        ├── follow_requests_screen.dart
        ├── scheduled_posts_screen.dart
        ├── announcements_screen.dart
        └── trending_screen.dart
```

---

## 2. Core Architectural Patterns

### Dependency Injection for Testability
Screens that talk to Mastodon or Amic accept optional client factory overrides:
- `MastodonClient Function(Account account)? clientFactory`
- `AmicClient Function(Account account)? amicClientFactory`

In production, these default to `appState.createMastodonClientFor(account)` and `appState.createAmicClientFor(account)`. In tests, inject `MockClient` from `package:http/testing.dart` so widget tests run deterministically with zero network calls.

### Multi-Server Identity & Canonical Handles
When viewing a user's profile (`ProfileScreen`), a local Mastodon account’s `acct` field may omit the domain (e.g. `ada` instead of `ada@mastodon.social`). Before querying *other* connected Mastodon servers or Amic for notes or moderation state, `ProfileScreen` resolves a canonical lowercase `user@host` handle using:
1. `acct` if it already contains `@`;
2. otherwise `Uri.tryParse(url)?.host` or `_effectiveViewer.host`.

On other Mastodon servers, the user’s remote account ID is resolved via `lookupAccount(canonicalHandle)` (with `search(..., type: 'accounts', resolve: true)` fallback when mutating notes/moderation). On Amic, items in `/v1/me/approved` are matched against both the canonical handle and normalized ActivityPub actor URLs (`https://host/users/user` and `https://host/@user`).

### Pagination Cursors (`timelineId` vs `id`)
For boosted/reblogged posts, `Status.id` is the inner post’s ID, while `Status.timelineId` preserves the outer timeline entry’s ID. `Status.paginationId` returns `timelineId` when present, and `MastodonClient` prioritizes `parseNextMaxIdFromLinkHeader(response.headers['link'])` (`rel="next"`) over the last item’s ID so boosts of old posts never corrupt `max_id` pagination.

### Anchored Scrolling (`CustomScrollView` Center Sliver)
Both `TimelineScreen` and `ThreadTreeView` use `CustomScrollView(center: centerKey)` with reverse-ordered slivers above the anchor and forward-ordered slivers below it. This guarantees that prepending newer posts or asynchronously loading thread ancestors never causes the viewport to jump.

### Server-Side Filters Enforcement
Mastodon Filters v2 attaches a `filtered` array to matching statuses:
- `Status.isHiddenByFilter` (`filter_action == 'hide'`): omitted when building timeline/list/tag/trending lists.
- `Status.filterWarningTitle` (`filter_action == 'warn'`): `PostBody` collapses the post behind a tap-to-reveal `"Filtered: <title>"` banner before rendering spoilers or content.

### Dialog Controller Lifecycle
Never dispose a `TextEditingController` immediately after `await showDialog(...)` — Flutter’s dialog dismiss animation may still rebuild the `TextField` for several frames. Always own dialog controllers inside a dedicated `StatefulWidget` dialog and dispose them in `State.dispose()` (see `_NoteEditorDialog` in `profile_screen.dart` and `_FilterEditorDialog` in `filters_screen.dart`).

---

## 3. Localization (`AppLocalizations`)

`lib/l10n/app_localizations.dart` is a zero-dependency localization table supporting `en`, `ru`, `de`, `es`, and `ca` via `AppLocalizationsScope`.

When adding a new UI string:
1. Add the getter (or parameterized method using `_fmt`) to `AppLocalizations`.
2. Add the key to all five language maps (`en`, `ru`, `de`, `es`, `ca`).
3. Verify `test/localizations_test.dart` passes across all supported locales.

---

## 4. Testing Strategy & Commands

Tests live under `test/` and cover pure-Dart core utilities, JSON models, storage resilience, HTTP client contracts, state stores, and end-to-end widget interactions:

| Test File | Scope |
|---|---|
| `core_and_models_test.dart` | HTML parser, relative time formatter, `Account`, `SpartanSettings`, `Status`, `ServerTools` models, `StorageService` |
| `exif_stripper_test.dart` | Lossless JPEG, PNG, and WebP metadata stripping |
| `link_sanitizer_test.dart` | Tracking query parameter stripping on URLs and text |
| `amic_and_mastodon_client_test.dart` | Full Mastodon v1/v2 & Amic HTTP client contracts & error handling |
| `thread_tree_test.dart` | Tree reconstruction, cycle/orphan safety, focal anchoring |
| `feed_thread_group_test.dart` | Timeline thread grouping |
| `feed_read_tracker_test.dart` | Device-local read tracking & idle collapse |
| `unified_feed_test.dart` | Multi-account feed merging & deduplication |
| `timeline_scroll_anchor_test.dart` | Anchored viewport stability when loading new toots |
| `notifications_test.dart` | Multi-account notification polling, merging & read markers |
| `profile_screen_test.dart` | Profile loading, follow toggle, multi-server notes (Mastodon + Amic) |
| `server_tools_test.dart` | Filters v2 UI & `PostBody` warnings, multi-server moderation, Lists, Hashtags, Moderation, Favourites, Follow Requests, Scheduled, Announcements, Trending |
| `tools_screen_test.dart` | Tools tab Bookmarks & Fediverse Search |
| `translation_service_test.dart` | Local-first LibreTranslate/Ollama & instance translation |
| `media_widgets_test.dart` | Image viewer, ALT dialog, compact failed placeholders |
| `localizations_test.dart` | Live language switching & multi-locale key checks |
| `update_service_test.dart` | GitHub Releases version comparison & skip logic |
| `widget_test.dart` | Thread collapsing, Settings, AppState, ComposeScreen (clipboard EXIF, visibility persistence, Amic mode) |

Run the full quality gate locally:

```bash
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
```
