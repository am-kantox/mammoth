# Mammoth Touch Gestures & Mobile Interactions Guide

This document is the complete reference for every touch gesture, swipe action, long-press shortcut, double-tap interaction, bottom sheet, and haptic cue across Mammoth.

Use the two navigation indexes below depending on what you are looking for:
- **[Part 1: Control → Gestures](#part-1-control--gestures)** — Look up any screen or UI control to see all gestures it responds to.
- **[Part 2: Gesture → Actions](#part-2-gesture--actions)** — Look up any gesture (e.g. *Long-Press*, *Swipe Left*, *Double-Tap*) to see everywhere it works in the app.
- **[Part 3: Haptic Feedback Map](#part-3-haptic-feedback-map)** — Tactile feedback intensities across interactions.
- **[Part 4: Desktop & Keyboard Equivalents](#part-4-desktop--keyboard-equivalents)** — Mouse and keyboard counterparts for desktop users.

---

## Quick Navigation

| By Control ([Part 1](#part-1-control--gestures)) | By Gesture ([Part 2](#part-2-gesture--actions)) |
|---|---|
| [App Shell & Navigation](#11-app-shell--navigation) | [Tap](#21-tap) |
| [Timeline Feed](#12-timeline-feed) | [Double-Tap](#22-double-tap) |
| [Post Cards & Action Bar](#13-post-cards--action-bar) | [Long-Press](#23-long-press) |
| [Thread Tree View](#14-thread-tree-view) | [Swipe Right (Start → End)](#24-swipe-right-start--end) |
| [Full-Screen Media Viewer](#15-full-screen-media-viewer) | [Swipe Left (End → Start)](#25-swipe-left-end--start) |
| [Notifications](#16-notifications) | [Swipe Up / Down (Vertical Drag)](#26-swipe-up--down-vertical-drag) |
| [Search](#17-search) | [Horizontal Feed / Carousel Swipe](#27-horizontal-feed--carousel-swipe) |
| [Compose](#18-compose) | [Pinch-to-Zoom & Pan](#28-pinch-to-zoom--pan) |
| [Profile](#19-profile) | [Pull-to-Refresh](#29-pull-to-refresh) |
| [Bookmarks, Tools & Moderation](#110-bookmarks-tools--moderation) | [Bottom Sheets & Drag Handles](#210-bottom-sheets--drag-handles) |

---

## Part 1: Control → Gestures

### 1.1 App Shell & Navigation
*Source: `lib/screens/home_shell.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **AppBar Account Avatar / Title** | Tap | Opens the **Account Switcher** bottom sheet (with drag handle) | — |
| **AppBar Account Avatar** | Long-Press | **Quick-cycles** immediately to the next connected account and shows a confirmation snackbar | Medium |
| **Compose FAB (`✏️`)** | Tap | Opens **Compose** for the active account | — |
| **Compose FAB (`✏️`)** | Long-Press | Opens the **Quick Compose** bottom sheet (New Post, Direct Message, or pick any connected writable account) | Medium |
| **Bottom Nav — Home (`🏠`)** | Tap (when on another tab) | Switches to the Timeline tab | — |
| **Bottom Nav — Home (`🏠`)** | Tap (when already on Timeline) | Marks visible posts read, collapses read blocks, refreshes, and scrolls to newest post | — |
| **Bottom Nav — Home (`🏠`)** | Long-Press | Jumps to Timeline, scrolls to top, and **force-refreshes** immediately | Medium |
| **Bottom Nav — Notifications / Tools / Amic** | Tap | Switches to that tab | — |
| **AppBar Search / Link / Settings icons** | Tap | Opens Search, Open Thread by URL prompt, or Settings | — |

### 1.2 Timeline Feed
*Source: `lib/screens/timeline_screen.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Feed Viewport** | Pull down from top | Refreshes all connected timelines without losing viewport anchor | Selection |
| **Feed Viewport** | Swipe Left (fast horizontal drag) | Advances timeline scope: **Home → Local → Federated** | Selection |
| **Feed Viewport** | Swipe Right (fast horizontal drag) | Moves back timeline scope: **Federated → Local → Home** | Selection |
| **Timeline Scope Bar (`🏠 / 👥 / 🌐`)** | Tap | Switches between Home, Local, and Federated feeds (tapping active Home collapses read blocks & jumps to newest) | Selection |
| **Lists Button (`☰`)** | Tap | Opens the thumb-friendly **Lists** bottom sheet (Home + all server lists & Lemmy communities) | Selection |
| **Show/Hide Replies Toggle (`💬`)** | Tap | Toggles inline replies visibility in the main feed | Selection |
| **Collapsed Read Block Tile** | Tap | Expands or collapses the grouped read posts inline | — |
| **New Posts Pill (`↑ N new posts`)** | Tap | Smoothly scrolls to the newest posts at the top | — |

### 1.3 Post Cards & Action Bar
*Source: `lib/widgets/feed_thread_card.dart`, `lib/widgets/thread_post_tile.dart`, `lib/widgets/post_body.dart`, `lib/widgets/mobile_gestures.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Post Card (Feed or Thread)** | Tap | Opens the full **Thread** view (in feed) or focuses the post (in thread) | — |
| **Post Card (Feed or Thread)** | Double-Tap | **Favourites** the post with an animated heart burst overlay | Light |
| **Post Card (Feed)** | Long-Press | Opens the **Post Actions** bottom sheet (Copy text, Copy link, Open in browser, Quote, Translate, View thread, Open profile, Edit) | Medium |
| **Post Card (Feed or Thread)** | Swipe Right | Bounce-back quick **Reply** (opens Compose replying to this post) | Light |
| **Post Card (Feed or Thread)** | Swipe Left | Bounce-back quick **Bookmark / Remove Bookmark** | Light |
| **Reply Button (`💬`)** | Tap | Opens Compose replying from the owning account | — |
| **Reply Button (`💬`)** | Long-Press *(multi-account)* | Opens **Choose Account** bottom sheet to reply from any connected Mastodon account | Medium |
| **Boost Button (`🔁`)** | Tap | Toggles Boost on the owning account | Light |
| **Boost Button (`🔁`)** | Long-Press | Opens **Quote Post** directly (single account) or **Boost / Quote Account Picker** bottom sheet (multi-account) | Medium |
| **Favourite Button (`♥`)** | Tap | Toggles Favourite on the owning account | Light |
| **Favourite Button (`♥`)** | Long-Press *(multi-account)* | Opens **Choose Account** bottom sheet to favourite from another account | Medium |
| **Bookmark Button (`🔖`)** | Tap | Toggles Bookmark on the owning account | Light |
| **Bookmark Button (`🔖`)** | Long-Press *(multi-account)* | Opens **Choose Account** bottom sheet to bookmark from another account | Medium |
| **Translate Button (`🌐`)** | Tap | Translates the post into your default target language | — |
| **Translate Button (`🌐`)** | Long-Press | Opens language picker to translate into a specific language | Medium |
| **Share Button (`↗`)** | Tap | Copies sanitized post link to clipboard | — |
| **Author Avatar / Name** | Tap | Opens the author's **Profile** screen | — |
| **Link Preview Card** | Tap | Opens sanitized URL externally (or opens direct audio/video inline in Media Viewer) | — |
| **Link Preview Card** | Long-Press | Copies the sanitized URL directly to clipboard | Medium |
| **Media Attachment / Carousel** | Tap | Opens the **Full-Screen Media Viewer** at that image/video | — |
| **Multi-Photo Carousel** | Swipe Left / Right | Pages through attached photos inline | — |
| **ALT Badge on Image** | Tap | Opens the **ALT Description** bottom sheet (selectable text + Copy button) | — |

### 1.4 Thread Tree View
*Source: `lib/widgets/thread_tree_view.dart`, `lib/widgets/thread_post_tile.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Thread Scroll View** | Pull down from top | Refreshes thread context (ancestors & descendants) | Selection |
| **Reply Node with Children** | Long-Press | **Collapses or expands** the entire reply branch | Medium |
| **Reply Node (Leaf, no children)** | Long-Press | Opens the **Post Actions** bottom sheet | Medium |
| **Depth Indentation Rails (left edge)** | Tap | Collapses or expands that node's reply branch | Medium |
| **Collapse Chevron (`^` / `v`)** | Tap | Collapses or expands that node's reply branch | Medium |
| **Collapsed Replies Banner (`+N hidden replies`)** | Tap | Expands the collapsed reply branch | Medium |
| **Reply Node** | Double-Tap | Favourites the reply with heart burst overlay | Light |
| **Reply Node** | Swipe Right / Swipe Left | Quick **Reply** (right) / **Bookmark** (left) | Light |
| **Sticky Reply Bar (bottom)** | Tap | Opens Compose replying to the focal post | — |

### 1.5 Full-Screen Media Viewer
*Source: `lib/widgets/image_viewer_dialog.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Image** | Double-Tap | Smoothly toggles **1.0× ↔ 2.5× zoom** centered on the tap point | Selection |
| **Image** | Pinch (2 fingers) | Continuous zoom from **1.0× to 4.5×** | — |
| **Zoomed Image** | Drag / Pan | Pans across the zoomed image | — |
| **Unzoomed Image / Video** | Swipe Down or Swipe Up | Drags media with live backdrop fade; releases past threshold (`110 px` or fast flick) to **dismiss** the viewer | Light |
| **Gallery (multiple attachments)** | Swipe Left / Right | Pages between attachments (locked while zoomed in so panning works cleanly) | — |
| **Backdrop (outside media)** | Tap | Dismisses the media viewer | — |
| **ALT Text Bar** | Tap `Hide ALT` / `Show ALT` | Toggles ALT caption visibility | — |

### 1.6 Notifications
*Source: `lib/screens/notifications_screen.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Notifications List** | Pull down from top | Refreshes notifications across all accounts | Selection |
| **All / Unread Filter Switch** | Tap | Filters between all notifications and unread only | Selection |
| **Unread Notification Row** | Swipe Right | Marks notification (and older) as **Read** | Light |
| **Notification Row** | Tap | Opens the referenced thread/post or actor profile and marks as read | — |
| **Author Avatar / Name** | Tap | Opens the actor's profile | — |

### 1.7 Search
*Source: `lib/screens/search_screen.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Scope Bar (`⊞ / 🗨️ / 👥 / #`)** | Tap | Switches scope (Everything, Posts, People, Hashtags) and re-runs active search | Selection |
| **Filters Toggle (`🎚️`)** | Tap | Expands or collapses the visual filter builder | Selection |
| **Author / Date Segmented Bars** | Tap | Selects author mode (`from:`) or date preset (`during:`, `after:`) | Selection |
| **Content Filter Icons** | Tap | Toggles `has:media`, `has:poll`, `has:embed`, `is:reply`, `is:sensitive`, `in:library`, `"exact"` | Selection |
| **Language Pill (`🌐`)** | Tap | Opens the **Language Picker** bottom sheet | Selection |
| **Reset Button (`↺`)** | Tap | Clears all active filters | Selection |
| **Result Account / Post** | Tap | Opens Profile or Thread | — |

### 1.8 Compose
*Source: `lib/screens/compose_screen.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Posting/Replying/Quoting As Field** | Tap *(multi-account)* | Opens the **Choose Account** bottom sheet to switch publishing account | Selection |
| **Visibility / Media / Poll / CW / E2EE Toolbar Icons** | Tap | Configures visibility, attaches media (with EXIF stripping), toggles poll/CW/E2EE | — |

### 1.9 Profile
*Source: `lib/screens/profile_screen.dart`*

| Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Profile Scroll View** | Pull down from top | Reloads profile metadata, relationships, notes, and posts | Selection |
| **Posts / Replies / Media Switch** | Tap | Switches the profile feed filter | Selection |
| **Add / Edit Note Button** | Tap | Opens the keyboard-aware **User Note** bottom sheet (with drag handle) | — |
| **Avatar / Banner** | Tap | Opens full-screen Media Viewer | — |

### 1.10 Bookmarks, Tools & Moderation
*Source: `lib/screens/tools_screen.dart`, `lib/screens/tools/*.dart`*

| Screen & Control | Gesture | Action | Haptic |
|---|---|---|---|
| **Bookmarks** — Bookmark card | Swipe Left | **Removes bookmark** and shows an **Undo** snackbar | Light |
| **Follow Requests** — Request row | Swipe Right | **Accepts** follow request | Light |
| **Follow Requests** — Request row | Swipe Left | **Rejects** follow request | Light |
| **Followed Hashtags** — Hashtag row | Swipe Left | **Unfollows** hashtag | Light |
| **Moderation** — Muted / Blocked user row | Swipe Left | **Unmutes** or **Unblocks** user | Light |
| **Moderation** — Blocked domain row | Swipe Left | **Unblocks** domain | Light |
| **Filters** — Filter card | Swipe Left | **Deletes** server filter | Light |
| **Lists** — List row | Swipe Left | **Deletes** list | Light |
| **Scheduled Posts** — Scheduled card | Swipe Left | **Cancels** scheduled post | Light |
| **Direct Messages** — Conversation row | Swipe Left | **Deletes** DM conversation (with confirmation) | Light |
| **All Tools Screens** — List view | Pull down from top | Refreshes data from server | — |

---

## Part 2: Gesture → Actions

### 2.1 Tap
- **AppBar Avatar / Title**: Open Account Switcher bottom sheet.
- **Timeline Lists Button**: Open Lists bottom sheet.
- **Search Language Pill**: Open Language Picker bottom sheet.
- **Compose Account Field**: Open Choose Account bottom sheet.
- **Profile Note Button**: Open User Note bottom sheet.
- **Post Card**: Open Thread view.
- **Post Action Icons**: Reply, Boost, Quote, Favourite, Bookmark, Edit, Translate, Share.
- **Thread Rails / Chevron / Collapsed Banner**: Toggle branch collapse.
- **ALT Badge**: Open ALT Description bottom sheet.
- **Media Viewer Backdrop**: Dismiss viewer.

### 2.2 Double-Tap
- **Post Card (Feed & Thread)**: Favourite post with an animated heart burst overlay (`Light` haptic).
- **Full-Screen Media Viewer (Image)**: Smoothly toggle `1.0× ↔ 2.5×` zoom centered on the tap point (`Selection` haptic).

### 2.3 Long-Press
- **AppBar Account Avatar**: Quick-cycle immediately to the next connected account (`Medium` haptic).
- **Compose FAB (`✏️`)**: Open Quick Compose bottom sheet (New Post, Direct Message, or pick account) (`Medium` haptic).
- **Bottom Nav Home (`🏠`)**: Jump to Timeline, scroll to top, and force-refresh (`Medium` haptic).
- **Feed Post Card**: Open Post Actions bottom sheet (Copy text, Copy link, Open in browser, Quote, Translate, View thread, Profile, Edit) (`Medium` haptic).
- **Thread Reply Node (with children)**: Collapse / expand entire reply branch (`Medium` haptic).
- **Thread Reply Node (leaf)**: Open Post Actions bottom sheet (`Medium` haptic).
- **Boost Button (`🔁`)**: Quote post directly (single account) or open Boost/Quote Account Picker bottom sheet (multi-account) (`Medium` haptic).
- **Reply / Favourite / Bookmark Buttons** *(multi-account)*: Open Choose Account bottom sheet to perform that action from another connected account (`Medium` haptic).
- **Translate Button (`🌐`)**: Open target language picker (`Medium` haptic).
- **Link Preview Card**: Copy sanitized URL to clipboard (`Medium` haptic).

### 2.4 Swipe Right (Start → End)
- **Feed Post Card**: Bounce-back quick **Reply** (`Light` haptic).
- **Thread Reply Node**: Bounce-back quick **Reply** (`Light` haptic).
- **Unread Notification**: Mark as **Read** (`Light` haptic).
- **Follow Request**: **Accept** request (`Light` haptic).
- **Timeline Viewport** *(fast flick)*: Move back scope (**Federated → Local → Home**) (`Selection` haptic).

### 2.5 Swipe Left (End → Start)
- **Feed Post Card**: Bounce-back quick **Bookmark / Remove Bookmark** (`Light` haptic).
- **Thread Reply Node**: Bounce-back quick **Bookmark / Remove Bookmark** (`Light` haptic).
- **Bookmark Card**: **Remove bookmark** with **Undo** snackbar (`Light` haptic).
- **Follow Request**: **Reject** request (`Light` haptic).
- **Followed Hashtag**: **Unfollow** hashtag (`Light` haptic).
- **Muted / Blocked User or Domain**: **Unmute / Unblock** (`Light` haptic).
- **Server Filter**: **Delete** filter (`Light` haptic).
- **User List**: **Delete** list (`Light` haptic).
- **Scheduled Post**: **Cancel** scheduled post (`Light` haptic).
- **DM Conversation**: **Delete** conversation (`Light` haptic).
- **Timeline Viewport** *(fast flick)*: Advance scope (**Home → Local → Federated**) (`Selection` haptic).

### 2.6 Swipe Up / Down (Vertical Drag)
- **Full-Screen Media Viewer (when unzoomed)**: Smoothly drag media with backdrop fade; release past threshold (`110 px` or fast flick) to dismiss (`Light` haptic).

### 2.7 Horizontal Feed / Carousel Swipe
- **Timeline Feed**: Fast horizontal swipe switches between **Home ↔ Local ↔ Federated** (`Selection` haptic).
- **Multi-Photo Post Carousel**: Smoothly pages between attached photos inline.
- **Full-Screen Media Viewer**: Pages between multiple media attachments (automatically locked while zoomed in).

### 2.8 Pinch-to-Zoom & Pan
- **Full-Screen Media Viewer (Image)**: Two-finger pinch zooms continuously from `1.0×` to `4.5×`; single-finger drag pans when zoomed.

### 2.9 Pull-to-Refresh
- **Timeline Feed, Thread View, Notifications, Profile, Bookmarks, and all Tools/Moderation screens**: Pull down from the top to fetch latest updates (`Selection` haptic on primary feeds).

### 2.10 Bottom Sheets & Drag Handles
All mobile pickers and contextual sheets use rounded modal bottom sheets with a top **drag handle** (swipe down on handle or tap scrim to dismiss):
- **Account Switcher** (AppBar avatar tap)
- **Quick Compose** (Compose FAB long-press)
- **Post Actions** (Post card long-press)
- **Multi-Account Action Picker** (Reply/Boost/Favourite/Bookmark long-press)
- **Timeline Lists Picker** (Lists button tap)
- **Search Language Picker** (Language pill tap)
- **Compose Account Selector** (Posting/Replying as field tap)
- **User Notes Editor** (Profile Add/Edit Note tap, keyboard-aware)
- **ALT Text Viewer** (Image ALT badge tap)

---

## Part 3: Haptic Feedback Map

*Implemented in `MammothHaptics` (`lib/widgets/mobile_gestures.dart`):*

| Intensity | Flutter API | Triggered By |
|---|---|---|
| **Light** | `HapticFeedback.lightImpact()` | Favourite tap/double-tap, Boost tap, Bookmark tap, Swipe action trigger (Reply, Bookmark, Mark Read, Remove, Accept/Reject, Delete), Media viewer swipe-to-dismiss |
| **Medium** | `HapticFeedback.mediumImpact()` | All long-press shortcuts (Account quick-cycle, Quick Compose sheet, Home force-refresh, Post Actions sheet, Multi-account picker, Branch collapse, Translate language picker, Link preview copy) |
| **Selection** | `HapticFeedback.selectionClick()` | Timeline scope bar & horizontal swipe, Timeline Lists & Replies toggles, Search segmented bars & filter icons, Notifications & Profile filter switches, Media viewer double-tap zoom, Pull-to-refresh snap |

---

## Part 4: Desktop & Keyboard Equivalents

Every mobile gesture remains accessible with mouse and keyboard on Linux, macOS, and Windows:
- **Swipe actions** (Reply, Bookmark, Remove, Accept/Reject, Delete, Unfollow, Unmute/Unblock) all retain their explicit clickable buttons or icons.
- **Timeline horizontal swipe** has the top segmented pill bar (`Home` / `Local` / `Federated`).
- **Media Viewer** supports `Esc` to close, `←` / `→` arrow keys to switch attachments, and mouse wheel / trackpad zoom.
- **Tooltips** appear on hover for every icon-only button across the AppBar, Bottom Navigation Bar, Timeline Toolbar, and Search Screen.
