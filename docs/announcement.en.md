# Mammoth — a quiet, tree-first Fediverse client

If you spend time on Mastodon or across multiple Fediverse instances, you already know how easily a good conversation can flatten into an unreadable wall of replies—or how tedious it becomes to juggle two or three accounts just to keep up with your own mentions. **Mammoth** is an open-source, cross-platform client (Android, Linux, macOS, iOS, and Web) built around a simple idea: reading the Fediverse should feel calm, structured, and respectful of your attention and privacy.

What makes Mammoth a pleasure to live in:

- **True nested threads, everywhere**: Conversations are reconstructed into real collapsible trees—both inside the dedicated thread view and inline in your main timeline. Long tangents fold away with a tap on the left rail, and whenever you open a notification, link, or reply, the screen anchors directly to that exact message while keeping all parent context smoothly scrollable above it.
- **One unified feed and one notification stream across all your accounts**: Connect as many Mastodon accounts as you use. Mammoth merges timelines and notifications by timestamp, deduplicates shared posts automatically, marks secondary accounts with a subtle top-right corner ribbon, and always replies, likes, boosts, and bookmarks from the account that owns the post.
- **Remembers what you've read—without nagging or draining battery**: Mammoth keeps track of what you've already seen on your device and gently folds contiguous already-read sections into compact *"Read 2 hours ago · N posts"* banners once you step away from the app, never collapsing posts out from under you while you're reading.
- **Spartan privacy by default**: Outgoing and incoming URLs are automatically stripped of tracking parameters (`utm_*`, `fbclid`, etc.), and uploaded images have EXIF/XMP/IPTC metadata losslessly removed before leaving your device—with clean, minimal toggles if you ever want to adjust them.
- **A dedicated Tools tab for power features**: Multi-account bookmarks, full Fediverse search (posts, users, hashtags, and remote URL resolution), and direct ActivityPub thread opening stay neatly tucked into one toolbox tab, keeping the main timeline uncluttered.
- **Built-in Amic integration**: Explore 2-hop Fediverse neighborhood graphs, topic/language-filtered suggestions, bridges, and "why-not" diagnostics via `amic.oeditus.com` right inside the client.

Mammoth isn't trying to replace every client out there or reinvent social media—it's simply a thoughtful tool for people who enjoy deep conversations, multiple accounts, and clean software. If any of that resonates with how you read the Fediverse, feel free to take it for a spin, browse the code, or share feedback whenever you like: https://github.com/am-kantox/mammoth
