# Mammoth Codebase Audit

**Date:** 2026-02
**Branch:** `fix/audit-2026-02`
**Base:** `main` @ `d5df490` (v0.6.1)
**Scope:** `/home/am/Proyectos/Personal/mammoth` — 64 source files (30 743 lines), 25 test files.

> **Status: all findings below have been addressed on this branch.**
> See [§5 What changed](#5-what-changed-on-this-branch) for the commit-level summary.
> Tests: 137 → 149, all passing. Line coverage 72.7%.
> `flutter analyze --fatal-infos --fatal-warnings` clean; `dart format` clean.

---

## 1. Strong parts

### 1.1 The scroll-anchoring engine (`lib/screens/timeline_screen.dart`)

The best-built thing in this repo, and it is tested as a behavioural contract rather
than by mocking widgets.

A `CustomScrollView` with a *center sliver* (`_centerSliverKey`, lines 61–62, 2163,
2189) so entries inserted above the anchor grow upward in negative scroll space
instead of pushing the viewport.

- `_captureViewportAnchor` (385–433) picks the topmost intersecting
  `_EntryViewportReporter` and deliberately prefers an entry whose top is within
  80 px of the viewport top, with a comment explaining that this stays below
  `RenderViewport`'s 250 px `cacheExtent` and therefore avoids
  `RenderSliverList`'s stale-`layoutOffset` correction.
- `_setStatePreservingViewport` (605–685) snapshots per-entry *structure signatures*
  (`_entryStructureSignature`, 376–383) for the prefix `0..anchorIndex` **before** the
  mutation and compares them **after**; if the prefix is unchanged it does no scroll
  work at all (`if (captured == null || prefixUnchanged) return;`, line 680).
- `_centerSliverEpoch` (60–62, 670–674) is bumped only when the anchor entry changed
  *and* the desired offset exceeds 200 px.
- `_scheduleViewportRevalidation` (554–603) re-checks the anchor over up to 4
  post-frame passes and corrects drift > 0.5 px, guarded by `_userScrollGeneration`
  so a user drag cancels it.

Verified by `test/timeline_scroll_anchor_test.dart` (1514 lines), which asserts
`(afterDy - beforeDy).abs() <= 1.5` after new toots arrive (line 120) and `<= 1.0`
after "Load older posts" (line 253).

### 1.2 `FeedReadTracker` (`lib/state/feed_read_tracker.dart`)

A clean state machine with an explicit idempotence guard. `collapseIfIdle()` returns
`false` with zero disk I/O when `_lastActiveAt` is not after `_lastCollapsedAt`
(lines 178–184). The display model is a sealed hierarchy (`FeedDisplayEntry` /
`ActiveFeedGroupEntry` / `CollapsedReadBlockEntry`, lines 36–63) consumed by
exhaustive `switch` expressions in `timeline_screen.dart` (338–354). `_pruneIfNeeded`
bounds persisted state at `maxStoredEntries = 1500`.

### 1.3 The E2EE layer (`lib/core/e2ee_service.dart`)

A real protocol implementation, not a façade: X25519 + HKDF-SHA256 +
XChaCha20-Poly1305 + Ed25519, with per-recipient CEK wrapping under a *fresh
ephemeral* X25519 keypair per message (271–305) and the sender always included in
the recipient map so sent DMs are self-decryptable (216–219). The envelope signature
is computed over a canonical re-serialisation of the unsigned fields (`unsignedEnv`,
308–322) and verified over the same reconstruction (391–412).
`E2eeDecryptedMessage.signatureVerified` is `bool?` with three-state semantics
(154–159). `E2eeKeyStore.observePeerKey` (133–162) implements TOFU correctly: a
changed key leaves the old pin intact and returns `keyChanged: true`.

### 1.4 `ExifStripper` (`lib/core/exif_stripper.dart`)

A genuine lossless parser with correct bounds handling. JPEG walks markers, strips
APP1/APP12/APP13/COM, and copies from SOS verbatim (108–112). PNG validates
`length < 0 || offset + totalChunkSize > bytes.length` and copies the remainder
rather than truncating (152–156). WebP recomputes the RIFF size and clears the VP8X
EXIF/XMP flag bits (208–214) — the detail most hand-rolled strippers miss.

### 1.5 HTTP client lifecycle

`http.Client` is created per call and closed in `finally` at ~100 call sites
(verified across `timeline_screen.dart`, `profile_screen.dart`,
`amic_hub_screen.dart`, `tools_screen.dart`, `notification_store.dart`,
`add_account_screen.dart`). `UpdateService.checkForUpdate` correctly tracks
`ownsClient` (line 249) so an injected test client is not closed.

### 1.6 CI

`.github/workflows/ci.yml` runs `dart format --output=none --set-exit-if-changed lib test`,
then `flutter analyze --fatal-infos --fatal-warnings`, then `flutter test --coverage`,
and *then* five platform builds that all `needs: validate`. `--fatal-infos` is the
strict setting most projects skip.

### 1.7 Test coverage

25 test files, testing the hard parts: `e2ee_dm_test.dart` (crypto + TOFU + UI),
`timeline_scroll_anchor_test.dart` (pixel invariants), `feed_read_tracker_test.dart`
(idempotence), `notifications_test.dart` (markers, dedupe against a background
poller), `exif_stripper_test.dart`, `lemmy_support_test.dart`,
`pixelfed_support_test.dart`.

### 1.8 Localization table

`AppLocalizations._t` (68–71) falls back key → English → the key itself.
`resolveLocale` (55–65) falls back to system locale then `en`. All five locales
carry the same ~180-key set.

---

## 2. Weaknesses & glitches to fix

| # | Kind | Location | Summary |
|---|------|----------|---------|
| 2.1  | Defect  | `timeline_screen.dart:1591-1594` | `activeAccount!` force-unwrap |
| 2.2  | Defect  | `timeline_screen.dart:850-854` | `_contextsByKey.clear()` before the empty-accounts early return |
| 2.3  | Defect  | `timeline_screen.dart:1108,1213` | `_loadMore` mutates pagination cursors before the `gen` guard |
| 2.4  | Defect  | `timeline_screen.dart:1109,1213` | `_loadingMore` never cleared when the `gen` guard trips |
| 2.5  | Defect  | `notification_store.dart:160-258` | `refresh()` is re-entrant; no in-flight guard |
| 2.6  | Defect  | `notification_store.dart:424-437` | `markAllRead` awaits N network calls before `cancelAll()` |
| 2.7  | Defect  | `home_shell.dart:136-139`, `timeline_screen.dart:1540-1563` | `TextEditingController` disposed before the dialog pop animation |
| 2.8  | Defect  | `timeline_screen.dart:840-848` | `setState` on every `AppState` notification; `_buildDisplayEntries` recomputed 2–3× per build |
| 2.9  | Smell   | `timeline_screen.dart` (2691 lines) | 12 responsibilities in one State class |
| 2.10 | Smell   | `timeline_screen.dart:623,642` | before/after snapshots can disagree about tracker state |
| 2.11 | Smell   | `translation_service.dart:180,186` | `_cache` never evicted |
| 2.12 | Smell   | `app_state.dart:122-221` | 12 near-identical setters, only 3 with an unchanged-guard |
| 2.13 | Smell   | `account.dart:158-190`, `status.dart:370-411` | `copyWith` cannot clear nullable fields |
| 2.14 | Smell   | 100+ `catch (_)` sites | silent swallowing in compose resolution and E2EE key load |
| 2.15 | Smell   | `timeline_screen.dart:2421-2429` | unguarded async unfollow, no error handling |
| 2.16 | Smell   | `timeline_screen.dart:1477-1483` | snackbar says "Copied clean link" even when sanitization is off |
| 2.17 | Smell   | `lemmy_client.dart:216-223` | fabricated `page:N` cursor on a full last page |
| 2.18 | Smell   | `timeline_screen.dart:89,901,2280` | `_error` dead on the main path, live only on Amic |
| 2.19 | Smell   | `timeline_screen.dart:2275` | Amic pull-to-refresh uses `reset: false` |
| 2.20 | Smell   | `timeline_screen.dart:2531-2690` | private reporters with an undocumented mount/unmount ordering contract |

---

## 3. Codebase improvement ideas

Ordered by value-for-effort.

| # | Effort | Idea |
|---|--------|------|
| 3.1  | Very low  | Add a coverage gate to CI (`lcov --summary` + threshold) |
| 3.2  | Medium    | Extract the viewport-anchor collaborator out of `TimelineScreenState` |
| 3.3  | Low       | Memoize `_buildDisplayEntries` |
| 3.4  | Low       | Bound the translation cache |
| 3.5  | Low       | Collapse the 12 `AppState` setters into one helper |
| 3.6  | Low       | `dart doc` coverage for the three clients' public API |
| 3.7  | Medium    | Shared `_AsyncScreenState` mixin for the 10 tool screens |
| 3.8  | Low       | `test/helpers/fixtures.dart` for repeated mock scaffolding |
| 3.9  | Low       | Machine-check the locale tables' key parity |
| 3.10 | Low       | Split the private reporters out of `timeline_screen.dart` |

---

## 4. UX improvement ideas

| # | Effort | Idea |
|---|--------|------|
| 4.1  | Low    | Surface E2EE key-store load failure instead of silently resetting |
| 4.2  | Low    | Surface reply/quote resolution failures before sending |
| 4.3  | Low    | Neutral "Copied link" wording when sanitization is off |
| 4.4  | Low    | Retry button on every tool screen's error banner |
| 4.5  | Low    | Localize the ~60 hardcoded English strings |
| 4.6  | Low    | Show the unfollow failure instead of swallowing it |
| 4.7  | Low    | Confirm before deleting a conversation |
| 4.8  | Medium | Empty-state guidance on the Amic home when `_amicMe == null` |
| 4.9  | Low    | Show which account an error came from in the timeline banner |
| 4.10 | Low    | Disable the compose Publish button while the text is empty instead of no-op |

---

## 5. What changed on this branch

### 5.1 Section 2 — defects & smells

| # | Change | Files |
|---|--------|-------|
| 2.1  | Removed the `activeAccount!` force-unwrap; the null case falls through to the welcome view | `timeline_screen.dart` |
| 2.2  | `_contextsByKey.clear()` moved next to the `_loadFeed(reset: true)` it belongs to | `timeline_screen.dart` |
| 2.3  | `_loadMore` accumulates pagination cursors locally and commits them only after the generation guard | `timeline_screen.dart` |
| 2.4  | `_loadingMore` is reset when the generation guard trips (was stuck `true`, killing infinite scroll) | `timeline_screen.dart` |
| 2.5  | `NotificationStore.refresh()` gained a `_refreshing` re-entrancy guard | `notification_store.dart` |
| 2.6  | `markAllRead` now updates all local read watermarks in one frame, cancels OS notifications, then syncs servers in parallel | `notification_store.dart` |
| 2.7  | New `showTextPromptDialog` owns its `TextEditingController`, fixing dispose-during-pop-animation | `widgets/text_prompt_dialog.dart`, `home_shell.dart`, `timeline_screen.dart` |
| 2.8  | `_buildDisplayEntries` memoized on a cheap key (was recomputed 2–3× per build) | `timeline_screen.dart` |
| 2.9  | Viewport-anchor logic extracted into `TimelineViewportAnchor` (~350 lines out of the State class) | `state/timeline_viewport_anchor.dart`, `timeline_screen.dart` |
| 2.10 | The memoization key makes before/after snapshots consistent by construction | `timeline_screen.dart` |
| 2.11 | Translation cache bounded at `maxCachedTranslations = 200` with FIFO eviction | `translation_service.dart` |
| 2.12 | 12 `AppState` setters collapsed into one `_updateSettings` helper; all now skip unchanged writes | `app_state.dart` |
| 2.13 | `Account.copyWith` / `Status.copyWith` gained `clear*` flags (matching the existing `MastodonSearchFilters` idiom) | `account.dart`, `status.dart` |
| 2.14 | Compose surfaces unresolved reply/quote targets as a snackbar; `E2eeKeyStore.loadFailed` surfaces a corrupt-store warning in the keys dialog | `compose_screen.dart`, `e2ee_key_store.dart`, `conversations_screen.dart` |
| 2.15 | `_unfollowOnAmic` extracted with error handling (was an unguarded async closure) | `timeline_screen.dart` |
| 2.16 | "Copied clean link" only when sanitization actually changed the URL | `timeline_screen.dart` |
| 2.17 | Removed the fabricated Lemmy `page:N` cursor; trusts the server's `next_page` | `lemmy_client.dart` |
| 2.18 | `_error` renamed `_amicError` and documented as Amic-path-only | `timeline_screen.dart` |
| 2.19 | Amic pull-to-refresh passes `reset: true` explicitly | `timeline_screen.dart` |
| 2.20 | Reporters moved to `widgets/viewport_reporter.dart` with the mount/unmount contract documented | `widgets/viewport_reporter.dart` |

### 5.2 Section 3 — improvement ideas

| # | Change | Files |
|---|--------|-------|
| 3.1  | CI enforces a 68% line-coverage floor via `lcov --summary` (current: 72.7%) | `.github/workflows/ci.yml` |
| 3.2  | `TimelineViewportAnchor` collaborator (see 2.9) | `state/timeline_viewport_anchor.dart` |
| 3.3  | `_buildDisplayEntries` memoization (see 2.8) | `timeline_screen.dart` |
| 3.4  | Translation cache bound + a test proving eviction | `translation_service.dart`, `translation_service_test.dart` |
| 3.5  | `_updateSettings` helper (see 2.12) + a test proving the no-op guard | `app_state.dart`, `widget_test.dart` |
| 3.6  | Doc comments on ~30 previously undocumented `MastodonClient` methods | `mastodon_client.dart` |
| 3.7  | `AsyncScreenState` mixin applied to all 10 tool screens; every error banner now has a Retry button | `state/async_screen_state.dart` + 10 screens |
| 3.8  | `test/helpers/fixtures.dart` with shared accounts, status builders, `testAppState`, `pumpThemedWidget` | `test/helpers/fixtures.dart` |
| 3.9  | `AppLocalizations.keysFor` + a test asserting all 5 locales carry identical key sets | `app_localizations.dart`, `localizations_test.dart` |
| 3.10 | Reporters moved out (see 2.20); `CollapsedReadBlockTile` also extracted and given its own test | `widgets/collapsed_read_block_tile.dart`, `collapsed_read_block_tile_test.dart` |

### 5.3 Section 4 — UX

| # | Change | Files |
|---|--------|-------|
| 4.1  | Corrupt E2EE key store now shows a red warning in the keys dialog | `e2ee_key_store.dart`, `conversations_screen.dart` |
| 4.2  | Unresolved reply/quote target on account switch shows a post-send snackbar | `compose_screen.dart` |
| 4.3  | Neutral "Copied link" wording when sanitization is off | `timeline_screen.dart` |
| 4.4  | Retry button on all 10 tool screens' error banners | via `AsyncScreenState` |
| 4.5  | 14 empty-state strings localized across all 5 locales | `app_localizations.dart` + 7 screens |
| 4.6  | Amic unfollow failure shows a snackbar | `timeline_screen.dart` |
| 4.7  | Deleting a conversation asks for confirmation | `conversations_screen.dart` |
| 4.8  | Amic home distinguishes "loading", "load failed + Retry", and "no notes yet" | `timeline_screen.dart` |
| 4.9  | (already present — errors carry `account.host`) | — |
| 4.10 | Compose Publish button disabled when there is nothing to send | `compose_screen.dart` |

### 5.4 New tests

| File | Covers |
|------|--------|
| `test/load_more_supersession_test.dart` | 2.3 + 2.4: a superseded load-more must not advance the cursor or leave the spinner stuck |
| `test/notification_store_concurrency_test.dart` | 2.5 + 2.6: overlapping `refresh()` delivers once; `markAllRead` updates locally before the network |
| `test/collapsed_read_block_tile_test.dart` | 3.10: singular/plural label, toggle, expand/collapse |
| `test/translation_service_test.dart` (new case) | 2.11: cache eviction |
| `test/widget_test.dart` (2 new cases) | 2.12: settings no-op guard; 2.13: `copyWith` clear flags |
| `test/localizations_test.dart` (new case) | 3.9: locale key parity |
