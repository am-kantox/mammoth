# Mammoth User Guide

Welcome to **Mammoth** — a spartan, privacy-first ActivityPub & Amic client built for legible conversation threads and effortless multi-account reading.

---

## 1. Connecting Accounts

Tap the account avatar/pill in the top-left of the app bar to open the **Account Switcher**, then tap **Add account**.

- **Mastodon-compatible servers** (`mastodon.social`, `mastodon.ml`, `infosec.exchange`, or any custom instance):
  - **OAuth2 sign-in**: opens your browser, authorizes Mammoth, and pastes the authorization code.
  - **Personal Access Token**: paste an existing token directly.
  - **Browse only (read-only)**: browse public local/federated timelines without signing in.
- **Amic (`amic.oeditus.com`)**:
  - Sign in or register a local Amic account to publish ActivityPub Notes, manage curated suggestions/notes, and run Fediverse discovery.
- **Unified Main Feed**:
  - When multiple accounts are connected, each account has a **Show in main feed** toggle in the Account Switcher. Posts from secondary accounts display a subtle colored corner ribbon so you always know which server they came from.

---

## 2. Reading Timelines & Threads

- **Icon-only navigation**:
  - Bottom tabs: **Timeline**, **Notifications**, **Tools**, **Amic** (hover or long-press for tooltips).
  - Top timeline switcher: **Home**, **Local**, **Federated**.
- **Anchored scrolling**: loading newer posts keeps the post you are currently reading anchored in place instead of jumping to the top; tap the *"N new posts"* pill when you are ready to jump up.
- **Device-local read tracking**: when Mammoth goes idle/backgrounded, contiguous blocks of already-read posts collapse into compact *"Read X ago · N posts"* banners that expand on tap.
- **Nested collapsible threads**:
  - Tap any vertical thread rail or the `^` / `v` chevron to collapse/expand a reply branch.
  - Use the thread toolbar to collapse or expand all branches at once, or jump directly to any ActivityPub thread by pasting its URL.
- **Media & ALT text**:
  - Tap any photo to open the zoomable full-screen image viewer.
  - Tap the **ALT** badge on an image to read and copy its full description.
- **Local-first translation**:
  - Tap the translate icon on any toot to translate into your default language; **long-press** it to pick a different target language.
  - Configure *Local first*, *Local only* (LibreTranslate / Ollama), or *Instance* translation in **Settings**.

---

## 3. Composing & Scheduling Posts

Tap the floating **+** button (or reply icon on any post):

- **Visibility picker**: tap the visibility pill (*Public*, *Unlisted*, *Followers*, *Direct*) to open the styled menu with descriptions. Mammoth **remembers your last chosen visibility** across sessions.
- **Photos & clipboard paste**: attach images from disk or paste directly from the clipboard. When **Strip EXIF** is enabled (default), EXIF/GPS/XMP/IPTC metadata is losslessly stripped before upload and the exact bytes removed are shown on the chip.
- **Link sanitization**: when enabled (default), tracking parameters (`utm_*`, `fbclid`, `gclid`, `si`, `ref`, etc.) are automatically removed before publishing (with a live notice banner).
- **Content warning (CW)**: tap the warning icon to add a spoiler/CW header.
- **Schedule post**: tap the clock icon to pick a future date and time (at least 6 minutes ahead) to schedule the post on your Mastodon server. Manage scheduled posts later under **Tools → Server → Scheduled posts**.

---

## 4. User Profiles: Multi-Server Notes & Moderation

Tap any user's avatar or name to open their **Profile**:

- **Personal Notes (all connected servers, Amic included)**:
  - Mammoth automatically loads your private personal notes about that user from **every connected Mastodon server and Amic** and displays them in the profile header, tagged with each account's color dot and handle.
  - Tap **Add note** (or the edit pencil on any existing note) to add, edit, or clear a note on any connected server. On Amic, adding a note for an actor not yet in your approved curation list automatically approves and saves the note.
- **Multi-Server Moderation (Mute / Block)**:
  - If a user is muted or blocked on any of your connected Mastodon servers, a status card appears right in their profile header.
  - Tap the **shield** icon next to the Follow button (or tap a status row) to **Mute/Unmute** (with duration: Indefinite, 1h, 24h, 7d and optional *Hide notifications*) or **Block/Unblock** that user on any connected Mastodon server.

---

## 5. Tools Tab

The **Tools** tab is organized into three sections:

- **Bookmarks**: merged bookmarks across all signed-in Mastodon accounts with one-tap removal.
- **Search**: search posts, `@users`, `#hashtags`, or paste an ActivityPub URL to resolve it.
- **Server** *(dedicated screens for Mastodon server features)*:
  0. **Direct messages (E2EE)**: encrypted DM inbox with automatic on-device decryption, Safety Number verification, and key backup/restore — see the dedicated **[E2EE Guide](E2EE_GUIDE.md)**.
  1. **Filters (Stop-words)**: create, edit, and delete server-side Mastodon Filters v2 rules (keywords, whole-word toggle, contexts, *Warn* vs *Hide* action, expiration). `Hide` filters omit matching posts from timelines; `Warn` filters collapse matching posts behind a tap-to-reveal *"Filtered: …"* banner.
  2. **Lists**: create, rename, and delete custom Lists, manage list members, configure replies policy & *Hide members from Home*, and browse any List's timeline.
  3. **Followed hashtags**: view, follow, and unfollow `#hashtags`, and tap any tag to open its live timeline.
  4. **Moderation**: review and unmute muted accounts, unblock blocked accounts, and block/unblock federated domains.
  5. **Favourites**: browse your server-side liked posts across connected accounts with one-tap unfavourite.
  6. **Follow requests**: accept or reject pending incoming follow requests (for locked accounts).
  7. **Scheduled posts**: view, reschedule, or cancel posts queued on your servers.
  8. **Announcements**: read and dismiss active announcements from your connected instances.
  9. **Trending**: browse trending hashtags, posts, and links on your instance.

---

## 6. Amic Hub

The **Amic** tab provides full access to `amic.oeditus.com`:

- **Discover**: Suggestions, echo-chamber-breaking Bridges, and Reciprocal recommendations with subject and language filters.
- **Graph**: Interactive 2-hop Fediverse neighborhood visualization.
- **Search & Why-Not**: Search indexed actors, queue polite crawls, inspect *Why-Not* explanations, and view corpus statistics.
- **Curated & History**: Manage approved suggestions (with personal notes and JSON export/import), bookmarks/history, and Fediverse sync.

---

## 7. Settings

Mammoth intentionally keeps settings spartan:

- **Privacy**: *Sanitize links* and *Strip EXIF from uploaded photos* (both enabled by default).
- **Appearance**: *Interface language* (System, English, Русский, Deutsch, Castellano, Català), *Theme* (Dark, Light, System), *Main color*, and *Thread lines* (B&W, Colored, None).
- **Translation**: *Local first / Local only / Instance*, default target language, and local LibreTranslate/Ollama endpoint.
- **Updates**: automatic daily GitHub Releases check + manual *Check for updates*.
