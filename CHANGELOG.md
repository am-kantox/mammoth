# Changelog

All notable changes to **Mammoth** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.9.1] - 2027-01-02

### Added
- **Image ALT text entry & editing** (`ComposeScreen`, `MastodonClient.editStatus`, `AppLocalizations`): replaced plain attachment chips in Compose with thumbnail attachment tiles featuring `+ ALT` / `ALT ✓` buttons and a thumb-friendly ALT text editor bottom sheet (with image preview, 1,500-character live counter, Clear/Cancel/Save) localized across all 5 locales (`en`, `ru`, `de`, `es`, `ca`). Newly attached images upload their `description` via `/api/v2/media`, and editing an existing post supports updating attachment ALT text via `media_attributes` on `PUT /api/v1/statuses/:id`.

## [0.9.0] - 2027-01-02

### Added
- **Emoji in handles setting** (`HandleEmojiMode`, `CustomEmoji`, `handle_emoji_formatter.dart`, `HandleNameText`, `SettingsScreen`, `InteractiveHelpScreen`): configurable rendering of emojis in author display names/handles with three modes across all 5 locales (`en`, `ru`, `de`, `es`, `ca`):
  - **All (download)** *(default)*: renders standard Unicode emojis and detects/downloads instance-specific `:shortcode:` custom emojis inline (using the disk-backed media cache with graceful text fallback).
  - **Common only**: shows standard Unicode emojis and leaves instance `:shortcode:` text as-is.
  - **Spartan (`🏴‍☠️ 💀 👽`)**: replaces flag emojis (country/region, subdivision tag flags, rainbow/trans/standalone flags) with `🏴‍☠️`, other common Unicode emojis with `💀`, and instance-specific `:shortcodes:` with `👽`.
  - Added an **Emoji in handles** card with live preview in Settings and a matching card in Interactive Help with live `♻` mode cycling and an interactive `❓` preview sheet.
- **No synchronous disk I/O guard** (`test/no_sync_io_test.dart`): automated test asserting that `lib/` contains zero synchronous `dart:io` filesystem calls.

### Fixed
- **Intermittent UI freezes when switching away from and back to the main feed during loads** (`MediaCacheBackend`, `MastodonClient`, `LemmyClient`, `HomeShell`, `TimelineScreen`, `TimelineViewportAnchor`, `PostBody`):
  - Replaced all synchronous disk I/O (`existsSync`, `statSync`, `readAsBytesSync`, `setLastModifiedSync`, `deleteSync`, `listSync`) in `MediaCacheBackend` with async I/O, coalesced concurrent `prune()` runs, bounded concurrent image downloads, and added HTTP request/download timeouts.
  - Added 15s default request timeouts to `MastodonClient` and `LemmyClient` feed/context/notification/list requests, made thread-context resolution non-blocking with supersession guards, and reused one `MastodonClient` per account per resolution pass.
  - Wrapped `HomeShell`'s `IndexedStack` tabs in `TickerMode`, deferred offstage/paused viewport revalidation in `TimelineScreen`, hardened `TimelineViewportAnchor` against unattached `RenderBox`es and dangling scroll holds, and eliminated redundant HTML DOM parses on `PostBody` rebuilds.

## [0.8.2] - 2027-01-02

### Added
- **Windows desktop build target & CI/release packaging** (`windows/`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `flutter_launcher_icons.yaml`, `LocalNotificationService`, `UpdateService`): scaffolded the native Win32 Flutter desktop runner (`mammoth.exe`) with generated Windows `.ico` launcher icon, Windows toast notification initialization/details, Windows release asset matching (`.zip`/`.exe`/`.msix`) in the updater, and automated `windows-latest` build and release ZIP packaging (`mammoth-<tag>-windows-x86_64.zip`).

## [0.8.1] - 2027-01-02

### Added
- **Configurable long-post collapsing (`▸ read more`)** (`PostBody`, `PostDisplaySettingsScope`, `html_text_parser.dart`, `SettingsScreen`, `InteractiveHelpScreen`): posts exceeding a configurable symbol limit (**N**, default `500`, `0` = off) now collapse to their first **M** paragraphs (default `2`, or a word-boundary ellipsis fallback for single-paragraph walls of text) while preserving links, sanitization, and rich formatting, followed by a localized HTML-`<details>`-like `▸ read more` clickable (`en`, `ru`, `de`, `es`, `ca`) that opens the full post in place. Added a **Long posts** card in Settings with presets and custom numeric inputs for **N** and **M**, and a **Long Posts** card in Interactive Help with live `♻` preset cycling and an interactive `❓` `▸ read more` demo.

## [0.8.0] - 2027-01-02

### Fixed
- **Android release signing & in-place upgrades** (`android/app/build.gradle.kts`, `.github/workflows/release.yml`, `android/gradle.properties`): switched Android release builds from ephemeral CI debug keys to a persistent release keystore loaded from `android/key.properties` (and GitHub Actions secrets in CI, guarded by `REQUIRE_RELEASE_SIGNING=true`), and unified `versionCode` across universal and ABI-split APKs (`force-version-code-ignoring-abi=true`). Fixes *"App not installed as package conflicts with an existing package"* when upgrading via the built-in updater or third-party stores such as Komi Store. *(Note: existing Android installs from `v0.7.3` or earlier require one final uninstall/reinstall to migrate onto the persistent release signing key; all subsequent updates will install cleanly in-place.)*

## [0.7.3] - 2027-01-01

### Added
- **Configurable disk-backed media cache** (`MediaCacheService`, `CachedNetworkImageProvider`, `SettingsScreen`): caches images, avatars (with `ResizeImage` downscaling), and video/GIFV poster thumbnails on disk under the OS cache directory with 128-bit URL hashing, atomic `.tmp` → rename writes, in-flight request deduplication, LRU eviction, and configurable TTL (default **3 days** for images/posters, at least **7 days** for avatars; `0` = off) and size cap (default **200 MB**). Full videos/GIFVs continue to stream only when opened, and decrypted E2EE media is never written to disk. Added a localized **Media cache** card in Settings with live usage display and one-tap **Clear** across all 5 locales (`en`, `ru`, `de`, `es`, `ca`).

## [0.7.2] - 2027-01-01

### Changed
- **Interactive Help toggle icon**: replaced `❤` with `♻` across `InteractiveHelpScreen` and all 5 locales (`en`, `ru`, `de`, `es`, `ca`).

### Fixed
- **Interactive Help sample thread demo 404**: passed `isSample: true` when opening `ThreadScreen` from Interactive Help so the sample thread opens and interacts locally in memory without issuing a failing `fetchStatusContext` (`MastodonApiException 404`) against the connected server.

## [0.7.1] - 2027-01-01

### Added
- **Interactive Help screen** (`Tools → Server tools → Interactive Help`, `InteractiveHelpScreen`): plain-language feature guide translated across all 5 locales (`en`, `ru`, `de`, `es`, `ca`) with live `❤` setting toggles/cyclers (Show Replies, Thread Lines, Link Sanitization, EXIF Stripping, Translation Mode, Theme, Default Post Visibility) and `❓` quick-demo buttons that open the respective screen with a demo tip or launch built-in interactive demos (Gesture Sandbox, Link Sanitizer before/after, and Interactive Sample Thread).

## [0.7.0] - 2027-01-01

### Added
- **Mobile-native touch gestures, haptics & bottom sheets** (`mobile_gestures.dart`, `docs/GESTURES.md`):
  - **Swipe actions**: vertical swipe-to-dismiss in the full-screen media viewer; bounce-back swipe right (Reply) and swipe left (Bookmark) on feed and thread post cards; horizontal swipe across Timeline to switch Home ↔ Local ↔ Federated; swipe right to mark unread notifications read; swipe right/left to accept/reject Follow Requests; swipe left to remove/unfollow/unmute/unblock/cancel/delete across Bookmarks (with Undo), Hashtags, Moderation, Filters, Lists, Scheduled Posts, and Direct Messages.
  - **Long-press shortcuts**: quick-cycle accounts on AppBar avatar; Quick Compose sheet on Compose FAB; force-refresh from top on Bottom Nav Home icon; Post Actions bottom sheet on post cards; multi-account action picker on Reply / Boost (with Quote) / Favourite / Bookmark; collapse/expand reply branch on thread nodes; copy sanitized URL on Link Preview cards.
  - **Double-tap gestures**: smooth `1.0× ↔ 2.5×` zoom centered on tap point in the media viewer, and zero-latency double-tap to Favourite with animated heart burst on post bodies.
  - **Thumb-friendly bottom sheets & haptics**: drag-handle modal bottom sheets for Account Switcher, Timeline Lists, Search Language, Compose Account Selector, User Notes editor, ALT text viewer, Post Actions, and Quick Compose; centralized `MammothHaptics` (`light`, `medium`, `selection`) across interactions.
  - **Gesture reference documentation**: added `docs/GESTURES.md` with dual indexes (**Control → Gestures** and **Gesture → Actions**), haptic feedback map, and desktop/keyboard equivalents.

### Changed
- **Icon-only Search screen & full localization** (`SearchScreen` / `VisualSearchView`, `AppLocalizations`): replaced verbose English button captions and filter headers with compact icon-only segmented pill bars and circular/pill icon toggles (`Icons.comment_outlined` for posts, `Icons.tune_rounded` with active count badge, `Icons.translate_rounded` language bottom sheet, and compact custom date pills), with complete localized tooltips and hints across all 5 locales (`en`, `ru`, `de`, `es`, `ca`).

## [0.6.4] - 2026-12-31

### Added
- **Server-fetched compose character limit & live counter** (`ComposeScreen`, `MastodonClient.fetchMaxStatusCharacters`): queries each instance's allowed character limit from `/api/v2/instance` (`configuration.statuses.max_characters`) with `/api/v1/instance` (`max_toot_chars`) fallback and per-instance caching, displays a live `used/max` counter (including content warning text) that updates when switching accounts, and stops accepting additional input once the limit is reached.

## [0.6.3] - 2026-12-31

### Added
- **Inline video, GIFV, and audio playback** (`MediaPlayerView`, `video_player`): tapping video, GIFV, or audio attachments (MP4, WebM, MOV, HLS, MP3, OGG, Opus, AAC/M4A, FLAC, WAV, etc.) opens an inline media player with play/pause/replay, seek scrubber, duration display, mute toggle, and external-player fallback (including unsupported desktop platforms).
- **MIME & media type detection** (`MediaTypeResolver`): classifies attachments by declared ActivityPub type, URL extension, and HTTP `Content-Type` probing (`HEAD` with 1-byte `Range` `GET` fallback and bounded FIFO cache) so extensionless or mislabeled video/audio URLs open in the player instead of failing as broken images.

### Fixed
- **Feed & Lemmy video/audio attachment rendering**: feed video/GIFV tiles now display a play button overlay and `VIDEO`/`GIF` badge (with a clean dark fallback when no poster is available), audio attachments render an inline `AUDIO` card instead of attempting `Image.network`, direct video/audio preview cards open in the media player, and `LemmyClient` classifies video/audio post and markdown URLs properly.

## [0.6.2] - 2026-12-31

### Fixed
- **Timeline stability & infinite scroll**: removed `activeAccount!` force-unwrap crash risk, ensured `_loadMore` no longer advances pagination cursors before the generation guard or leaves `_loadingMore` stuck `true`, and cleared `_contextsByKey` alongside its reload.
- **Notification store concurrency & read watermarks**: added a re-entrancy guard to `NotificationStore.refresh()` and updated all local read watermarks in a single frame inside `markAllRead` before issuing network calls.
- **Dialog controller lifecycle & compose account switching**: introduced `showTextPromptDialog` owning its `TextEditingController` across pop animations, and surfaced a snackbar warning when switching accounts in `ComposeScreen` cannot resolve the reply/quote target instead of silently posting a stale ID.
- **E2EE key persistence, Lemmy pagination & translation cache**: flagged corrupt persisted E2EE keys (`loadFailed`) with a user-facing warning instead of silent reset, removed fabricated `page:N` cursors in `LemmyClient` that fetched an extra empty page, and bounded `TranslationService` cache to 200 entries with FIFO eviction.
- **Settings, models & Amic feed polish**: collapsed 12 settings setters into `_updateSettings` with unchanged-write short-circuiting, added `clear*` flags to `Account.copyWith`/`Status.copyWith`, extracted `_unfollowOnAmic` with error handling, passed `reset: true` on Amic refresh, and only showed "Copied clean link" when URL sanitization actually changed the link.

### Changed
- **Architecture & maintainability**: extracted `TimelineViewportAnchor` out of `TimelineScreenState`, memoized `_buildDisplayEntries`, applied `AsyncScreenState` mixin across all 10 tool screens (adding Retry buttons to every error banner), moved `EntryViewportReporter`/`VisibleGroupReporter` and `CollapsedReadBlockTile` into dedicated widgets, added doc comments across `MastodonClient`, centralized test fixtures, and enforced a 68% line-coverage floor in CI (149 tests passing).
- **UX & localization**: localized 14 empty-state strings across all 5 locales with a locale key parity test, added confirmation before deleting a DM conversation, distinguished loading / load-failed+Retry / empty states on Amic home, and disabled the Compose Publish button when there is nothing to send.

## [0.6.1] - 2026-12-31

### Added
- **Visual Mastodon search builder** (`SearchScreen` / `VisualSearchView`): plain-English search screen accessible from the top AppBar and the Tools Search tab, supporting lookup-as-you-type author filtering (`from:`), media/poll/link/reply/CW/library/exact-phrase chips (`has:`, `is:`, `in:`), date presets & calendar pickers (`during:`, `after:`, `before:`), language dropdown (`language:`), and live query preview.
- **`@mention` autocomplete in `ComposeScreen`**: typing `@` followed by 2+ nickname characters opens a search-as-you-type suggestion dropdown prioritizing prefix matches and inserting the full `@user@host` handle on tap.
- **"Posting as" / "Replying as" account dropdown in `ComposeScreen`**: switch between any writable account directly while composing or replying (defaulting to the active account for new posts and the receiving account for replies), with automatic cross-account status URI resolution when replying or quoting from another account.
- **Default publication visibility in Settings**: added a Default publication visibility dropdown in `SettingsScreen` synced with `ComposeScreen`'s persisted visibility preference.

## [0.6.0] - 2026-12-31

### Added
- **Pixelfed support**: added **Pixelfed.social** preset, automatic server software detection (`/api/v1/instance` for Pixelfed, GoToSocial, Akkoma, Pleroma, Mastodon), Pixelfed-compatible OAuth scope fallback (`read write follow`), `/api/v2/media` → `/api/v1/media` upload fallback, photo-first compose guidance/validation (including captionless photo posts), and a swipeable `_MediaCarousel` for 5–20 photo albums.
- **Lemmy support**: added `ServerKind.lemmy`, **Lemmy.world** preset, `LemmyClient` (`/api/v3/*` login with optional 2FA, guest browsing, paginated `Subscribed`/`Local`/`All`/community feeds, Markdown-to-HTML rendering with inline image extraction and link previews, nested comment trees via `comment.path`, upvoting, saving, and creating posts/comments), unified feed interleaving alongside Mastodon & Pixelfed, Lemmy communities in the top-bar switcher, collapsible `ThreadTreeView` comment threads, and Lemmy community/title/URL compose UI.

## [0.5.3] - 2026-12-30

### Added
- **Top-bar Lists switcher with persisted default list**: switch directly between the main Home feed and any Mastodon List from the timeline top bar; the last chosen list is stored and restored as the default main screen on future launches.
- **Top-bar Show/Hide replies toggle**: quickly toggle whether replies (`inReplyToId != null`) are shown in the main feed right from the top bar while keeping the viewport anchored.
- **Configurable notification polling interval**: set automatic notification polling to any number of minutes (`0` = never, default `15`) in Settings; honored across in-app polling, Android (`WorkManager` + `AlarmManager`), and iOS (`BGAppRefreshTask`).

### Fixed
- **Zero-jump viewport when loading older toots on tall posts**: avoided shifting the `center` sliver when nothing above the viewed post changed, preferred anchoring on-screen headers so `RenderSliverList` stays at `scrollOffset == 0.0` (preventing stale-`layoutOffset` `scrollOffsetCorrection` jumps on tall posts), and applied `_resolveFeedContexts` updates inside `_setStatePreservingViewport`.
- **Server-side toot translation reliability**: retried `POST /api/v1/statuses/:id/translate` with `application/x-www-form-urlencoded` (and once without `lang`) on 400/406/415/422, handled `spoiler_text`, shortened local loopback timeout to 2s, and added multi-account URI-resolution fallback when the owning server is read-only or has translation disabled.

## [0.5.2] - 2026-12-30

### Fixed
- **Sticky viewport when loading older toots at the bottom of the main feed**: anchored `_loadMore()` and `_resolveFeedContexts()` updates via `_setStatePreservingViewport` so older posts sorting above the current position (e.g., multi-account feeds, boosts, or thread merges) never jump the viewport, cancelled stale ballistic scroll animations across `center` sliver shifts, deferred scroll-triggered pagination until after layout, and fixed the bottom loading footer height so toggling the spinner never nudges the feed.

## [0.5.1] - 2026-12-30

### Added
- **Reply participant layout & cursor placement**: replying to a post now pre-populates the direct author on top, leaves a blank line with the cursor placed right in between, and puts all other conversation participants below (deduplicated and excluding your own account).
- **Quote button & quote posts**: added a Quote button beside the Retoot/Boost button across timeline, thread, and profile action bars whenever quoting is allowed (`public`/`unlisted` posts without denied `quote_approval`), with a quoted-post preview in `ComposeScreen`, Mastodon 4.5+ `quoted_status_id` support (with URL fallback for older servers), and embedded quoted-post cards in `PostBody`.

## [0.5.0] - 2026-12-30

### Fixed
- **Feed jump when favouriting, boosting, bookmarking, or editing a toot**: updated in-place status mutations in `TimelineScreen` without shifting the `center` sliver, preserved outer boost metadata and server-side filter matches via `Status.mergeUpdated` across timeline, thread, and profile views, added `findChildIndexCallback` to timeline slivers, and reserved action-bar text height on 0→1 count transitions so cards never shift or lose local state.

## [0.4.3] - 2026-12-29

### Added
- **Edit own Mastodon toots**: edit your own posts directly from the timeline, thread view, and profile screen (`PUT /api/v1/statuses/:id`), loading raw source text and preserving existing media attachments.
- **Desktop system tray (Linux/macOS)**: close-to-tray behavior with an explicit **Quit Mammoth** action in Settings.
- **Stacked OS notifications**: groups system notifications under a single summary on Android (`InboxStyle`) and threads them on iOS/macOS.
- **Lock-screen background notification polling (~15 min)**: added a Doze-resistant Android `AlarmManager.setAndAllowWhileIdle` receiver (`NotificationPollAlarmReceiver`) alongside `WorkManager` (surviving reboots and app updates), plus iOS `BGAppRefreshTask` support and watermark deduplication so notifications delivered while locked never alert twice on unlock.

### Fixed
- **Viewport stability across lock/unlock, metric changes, and cold restarts**: stopped collapsing visible read posts when locking/backgrounding the phone, continuously persist the viewed message ID and pixel offset per timeline, and explicitly restore the exact viewport position on unlock, screen metric changes, cold restart, and in-place post updates.

## [0.4.2] - 2026-12-29

### Fixed
- **Top Home button re-tap on Timeline**: replaced `SegmentedButton` with a custom tappable segmented bar so tapping the top **Home** button while already on Home immediately marks visible posts read & collapses read blocks, scrolls up while refreshing from all connected servers, and lands on the newest toot.

## [0.4.1] - 2026-12-29

### Added
- **Home button refresh on main feed** (`HomeShell` / `TimelineScreen`): tapping the Home button while already on the main feed marks visible posts as read and collapses read blocks (matching backgrounding), downloads the latest updates from all connected servers, and scrolls up to the newest toot.

### Fixed
- **"Load older posts" pagination & viewport stability**: fetches ~100-post batches across pages (`limit: 40`), sorts boosted posts by their boost timestamp (`timelineCreatedAt`), validates viewport anchors against the rebuilt display list before shifting `center`, and runs multi-pass post-frame revalidation so the currently viewed post never jumps.

## [0.4.0] - 2026-12-29

### Added
- **Tier 1 End-to-End Encrypted Direct Messages ([FEP-e2ee-dm](docs/fep-e2ee-dm.md))**:
  - Pure-Dart X25519 + HKDF-SHA256 + XChaCha20-Poly1305 + Ed25519 multi-recipient encryption (`MAMMOTH-E2EE-v1:...`) with optional inline encrypted media support and passphrase-protected key backup/restore (`MAMMOTH-KEY-BACKUP-v1:...`).
  - **Direct Messages (E2EE)** inbox (`ConversationsScreen`) on **Tools → Server** with inline decryption and one-tap `Mammoth Key` (`mkey1:...`) publishing to Mastodon profile metadata fields.
  - Lock toggle in `ComposeScreen` for `direct` posts (refuses to send plaintext if any `@mentioned` recipient lacks a published key), automatic decryption & signature verification badges in `PostBody`, and TOFU Safety Number verification & key-change warnings in `ProfileScreen`.
- **Remembered post visibility & modern picker** (`ComposeScreen`): persists the user's last selected visibility (`public`, `unlisted`, `private`, `direct`) across sessions and replaces the plain dropdown with a styled capsule trigger and icon+description popup menu.
- **Multi-server user notes in profiles** (`ProfileScreen`): loads, displays, and edits private personal notes for any user across all connected authenticated servers — both Mastodon (`/api/v1/accounts/:id/note`) and Amic (`/v1/me/approved/note`, with automatic approval on 404).
- **Multi-server profile moderation** (`ProfileScreen`): displays active Mute/Block status from all connected Mastodon servers and lets you mute/unmute (with duration & hide-notifications options) or block/unblock on any connected server.
- **Server-side tools on the Tools tab** (`ToolsScreen` → **Server**):
  - **Filters (stop-words)** (`/api/v2/filters`): create, edit, and delete server-side keyword filters; honors `hide` filters in timelines and collapses `warn` filters behind a tap-to-reveal banner in `PostBody`.
  - **Lists** (`/api/v1/lists`): create/edit/delete lists, manage members, and view list timelines.
  - **Followed Hashtags** (`/api/v1/followed_tags`): follow/unfollow tags and browse live tag timelines.
  - **Moderation**: manage muted accounts, blocked accounts, and domain blocks.
  - **Favourites**, **Follow Requests**, **Scheduled Posts** (plus schedule picker in `ComposeScreen`), **Server Announcements**, and **Trending** (tags, posts, links).
- **Documentation, tests & tooling**:
  - Added [docs/USER_GUIDE.md](docs/USER_GUIDE.md), [docs/E2EE_GUIDE.md](docs/E2EE_GUIDE.md), [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), [docs/fep-e2ee-dm.md](docs/fep-e2ee-dm.md), and [docs/ROADMAP.md](docs/ROADMAP.md) (documenting planned Tier 2 Signal/MLS-grade E2EE).
  - Expanded unit and widget test suite to 89 tests covering core parsers, models, storage, Mastodon/Amic API clients, E2EE crypto/UI, and all Tools screens.
  - Added version-controlled `.githooks/pre-commit` hook enforcing whitespace checks, `dart format`, `dart fix --dry-run`, strict `dart analyze` / `flutter analyze`, and `flutter test`.

## [0.3.1] - 2026-12-28

### Changed
- **Captionless icon-only navigation**: bottom navigation bar (Timeline / Notifications / Tools / Amic) and top timeline switcher (Home / Local / Federated) now display icons only with localized tooltips so long translations never wrap or crowd the layout.

### Fixed
- **"Load older posts" pagination**: preserved the outer `timelineId` on boosted posts, parsed Mastodon's `Link` (`rel="next"`) cursor header across timeline and profile feeds, advanced past duplicate-only pages, and surfaced pagination errors cleanly.
- **Minimal-height failed image placeholders**: images that fail to load in post media grids, link preview cards, and profile headers now shrink to a compact single-line bar (or 0 height when `hideOnError` is enabled) instead of keeping a tall 16:9 / 4:3 empty box, while keeping the `ALT` button accessible.

## [0.3.0] - 2026-12-28

### Added
- **Android lock-screen & tray notifications**: background WorkManager polling for Mastodon notifications with native Android tray/lock-screen alerts and a subtle in-app bell indicator.
- **Interface localization** (`AppLocalizations`, #11): translated the UI into Russian, German, Castellano (Spanish), and Catalan, with live language selection in Settings.
- **Local-first toot translation** (`TranslationService`, `TranslationPanel`, #10): translate toots to any language using a local LibreTranslate/Ollama endpoint (`localFirst` / `localOnly`) or the Mastodon instance translation API.
- **User profiles** (`ProfileScreen`, #12): tapping an avatar or handle opens the account's profile screen with posts and follow/unfollow controls.
- **Full-screen zoomable image viewer** (`ImageViewerDialog`, #7): interactive pinch-to-zoom image viewer with ALT-text caption support.
- **Clickable ALT badge** (#9): tapping the bottom-left `ALT` caption on media opens an accessible dialog displaying the full image description.

### Changed
- **Anchored timeline viewport** (`TimelineScreen`, #13): switched the feed to `CustomScrollView` with a `center` sliver so loading new toots preserves the current scroll position without jumping.
- **Image loading placeholder** (#8): displays an explicit `⌛ Loading…` placeholder while remote media images are loading.

### Fixed
- Added R8/ProGuard keep rules (`android/app/proguard-rules.pro`) for Room (`WorkDatabase_Impl`), WorkManager (`NotificationPollWorker`), and AndroidX Startup so Android release APKs launch cleanly without `NoSuchMethodException`.

## [0.2.0] - 2026-12-28

### Added
- **Unified multi-account Notifications**: fetches, polls, and merges notifications from all signed-in Mastodon accounts sorted by timestamp, with per-account read markers, subtle top-right account color ribbons for secondary accounts, and owning-account thread navigation.
- **Device-local read tracking & idle collapsing** (`FeedReadTracker`): remembers read posts locally on-device and collapses contiguous read blocks into expandable *"Read X ago · N posts"* banners only when the app transitions to background/idle (guarded by `lastActiveAt` vs `lastCollapsedAt` so repeated idle cycles do zero redundant work).
- **Tools tab** (`ToolsScreen`): power-user toolbox tab combining multi-account **Bookmarks** (merged and sorted by timestamp with unbookmark support) and **Fediverse Search** (posts, users, hashtags, and ActivityPub URL resolution).
- **Auto-update from GitHub Releases** (`UpdateService`): checks `am-kantox/mammoth` releases on startup and at most once daily on resume (plus manual **Check for updates** in Settings), with direct in-app APK download & Android package installer launch via `FileProvider` and browser download links on desktop/Web.
- English and Russian release announcements in `docs/announcement.en.md` and `docs/announcement.ru.md`.

### Changed
- **Exact focal-post scroll anchoring** (`ThreadTreeView`): switched to `CustomScrollView` with a `center` sliver so opening any notification, link, or reply anchors directly to the target message even as ancestor posts load asynchronously above it.
- **Amic Hub**: Person of Interest field now stays synced with the current active account across account additions and switches (while preserving manual edits).
- Replaced the hardcoded sample Threads tab in the bottom navigation bar with the **Tools** tab (**Timeline · Notifications · Tools · Amic**).
- Consolidated macOS and iOS CI/Release jobs into a single `macos-latest` runner job to halve macOS runner contention.

### Fixed
- Raised Android `compileSdk` to `maxOf(flutter.compileSdkVersion, 37)` in `android/app/build.gradle.kts` to satisfy `flutter_local_notifications` and `androidx.core:1.19.0`.

## [0.1.0] - 2026-12-28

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
