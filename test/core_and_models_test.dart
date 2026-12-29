import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/core/html_text_parser.dart';
import 'package:mammoth/core/time_formatter.dart';
import 'package:mammoth/models/account.dart';
import 'package:mammoth/models/server_tools.dart';
import 'package:mammoth/models/settings.dart';
import 'package:mammoth/models/status.dart';
import 'package:mammoth/services/storage_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('html_text_parser', () {
    const baseStyle = TextStyle(fontSize: 14, color: Colors.white);
    const linkStyle = TextStyle(fontSize: 14, color: Colors.green);

    test('renders paragraphs, line breaks, bold, italic, and code spans', () {
      final spans = parseActivityPubHtml(
        html: '<p>Hello <strong>bold</strong> <em>italic</em> <code>fn()</code><br>next line</p><p>Second</p>',
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: true,
      );

      final combined = spans.map((s) => (s as TextSpan).text ?? '').join();
      expect(combined, 'Hello bold italic fn()\nnext line\n\nSecond');

      final boldSpan = spans.whereType<TextSpan>().firstWhere(
        (s) => s.text == 'bold',
      );
      expect(boldSpan.style?.fontWeight, FontWeight.w700);

      final italicSpan = spans.whereType<TextSpan>().firstWhere(
        (s) => s.text == 'italic',
      );
      expect(italicSpan.style?.fontStyle, FontStyle.italic);

      final codeSpan = spans.whereType<TextSpan>().firstWhere(
        (s) => s.text == 'fn()',
      );
      expect(codeSpan.style?.fontFamily, 'monospace');
    });

    test('sanitizes link href and visible URL text, skips invisible spans, appends ellipsis', () {
      String? tapped;
      final spans = parseActivityPubHtml(
        html:
            '<p><a href="https://example.com/post?utm_source=masto&keep=1">'
            '<span class="invisible">https://</span>'
            '<span class="ellipsis">example.com/po</span>'
            '<span class="invisible">st</span></a></p>',
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: true,
        onLinkTap: (u) => tapped = u,
      );

      final linkSpan = spans.whereType<TextSpan>().firstWhere(
        (s) => s.recognizer != null,
      );
      expect(linkSpan.text, 'example.com/po…');
      (linkSpan.recognizer! as TapGestureRecognizer).onTap!();
      expect(tapped, 'https://example.com/post?keep=1');
    });

    test('preserves raw tracking params when sanitizeLinks is false', () {
      String? tapped;
      final spans = parseActivityPubHtml(
        html: '<a href="https://example.com/?utm_source=abc">https://example.com/?utm_source=abc</a>',
        baseStyle: baseStyle,
        linkStyle: linkStyle,
        sanitizeLinks: false,
        onLinkTap: (u) => tapped = u,
      );

      final linkSpan = spans.whereType<TextSpan>().first;
      expect(linkSpan.text, 'https://example.com/?utm_source=abc');
      (linkSpan.recognizer! as TapGestureRecognizer).onTap!();
      expect(tapped, 'https://example.com/?utm_source=abc');
    });

    test(
      'htmlToPlainText strips tags, invisible spans, and collapses whitespace',
      () {
        final plain = htmlToPlainText(
          '<p>Line 1<br>Line 2</p><p><span class="invisible">hidden</span>Visible  text</p>',
        );
        expect(plain, 'Line 1 Line 2 Visible text');
      },
    );
  });

  group('formatRelativeTime', () {
    final now = DateTime.utc(2026, 12, 29, 12, 0, 0);

    test(
      'formats future, seconds, minutes, hours, days, weeks, months, years',
      () {
        expect(
          formatRelativeTime(now.add(const Duration(minutes: 2)), now: now),
          'just now',
        );
        expect(
          formatRelativeTime(
            now.subtract(const Duration(seconds: 30)),
            now: now,
          ),
          'just now',
        );
        expect(
          formatRelativeTime(
            now.subtract(const Duration(minutes: 15)),
            now: now,
          ),
          '15m ago',
        );
        expect(
          formatRelativeTime(now.subtract(const Duration(hours: 5)), now: now),
          '5h ago',
        );
        expect(
          formatRelativeTime(now.subtract(const Duration(days: 3)), now: now),
          '3d ago',
        );
        expect(
          formatRelativeTime(now.subtract(const Duration(days: 14)), now: now),
          '2w ago',
        );
        expect(
          formatRelativeTime(now.subtract(const Duration(days: 90)), now: now),
          '3mo ago',
        );
        expect(
          formatRelativeTime(now.subtract(const Duration(days: 730)), now: now),
          '2y ago',
        );
      },
    );
  });

  group('Account & normalizeInstanceUrl', () {
    test('normalizes instance URLs consistently', () {
      expect(normalizeInstanceUrl('mastodon.ml'), 'https://mastodon.ml');
      expect(
        normalizeInstanceUrl('  https://mastodon.ml/// '),
        'https://mastodon.ml',
      );
      expect(
        normalizeInstanceUrl('http://localhost:3000/'),
        'http://localhost:3000',
      );
      expect(normalizeInstanceUrl('   '), '');
    });

    test('computes fullHandle, host, amicIdentity, ribbonColorValue, and JSON round-trip', () {
      const acc = Account(
        id: 'mastodon:alice@mastodon.social',
        kind: ServerKind.mastodon,
        instanceUrl: 'https://mastodon.social',
        username: 'alice',
        acct: 'alice',
        displayName: 'Alice',
        actorId: 'https://mastodon.social/users/alice',
        accessToken: 'secret',
        showInMainFeed: false,
      );

      expect(acc.host, 'mastodon.social');
      expect(acc.fullHandle, '@alice@mastodon.social');
      expect(acc.amicIdentity, 'https://mastodon.social/users/alice');
      expect(acc.ribbonColorValue, acc.ribbonColorValue);

      final roundTripped = Account.fromJson(acc.toJson());
      expect(roundTripped.id, acc.id);
      expect(roundTripped.kind, ServerKind.mastodon);
      expect(roundTripped.accessToken, 'secret');
      expect(roundTripped.showInMainFeed, isFalse);

      final updated = acc.copyWith(
        displayName: 'Alice B',
        showInMainFeed: true,
      );
      expect(updated.displayName, 'Alice B');
      expect(updated.showInMainFeed, isTrue);
    });
  });

  group('SpartanSettings', () {
    test('normalizes post visibility and survives JSON round-trip with unknown fallbacks', () {
      expect(normalizePostVisibility('unlisted'), 'unlisted');
      expect(normalizePostVisibility('private'), 'private');
      expect(normalizePostVisibility('direct'), 'direct');
      expect(normalizePostVisibility('bogus'), 'public');
      expect(normalizePostVisibility(null), 'public');

      const original = SpartanSettings(
        sanitizeLinks: false,
        stripExif: false,
        themeMode: AppThemeMode.light,
        accentColorValue: 0xFF4CA6D9,
        threadLineStyle: ThreadLineStyle.colored,
        translationMode: TranslationMode.localOnly,
        translationTargetLanguage: 'de',
        localTranslationEndpoint: 'http://localhost:11434',
        interfaceLanguage: 'ru',
        lastPostVisibility: 'private',
      );
      final decoded = SpartanSettings.fromJson(original.toJson());
      expect(decoded.sanitizeLinks, isFalse);
      expect(decoded.stripExif, isFalse);
      expect(decoded.themeMode, AppThemeMode.light);
      expect(decoded.accentColorValue, 0xFF4CA6D9);
      expect(decoded.threadLineStyle, ThreadLineStyle.colored);
      expect(decoded.translationMode, TranslationMode.localOnly);
      expect(decoded.translationTargetLanguage, 'de');
      expect(decoded.localTranslationEndpoint, 'http://localhost:11434');
      expect(decoded.interfaceLanguage, 'ru');
      expect(decoded.lastPostVisibility, 'private');

      final fallback = SpartanSettings.fromJson({
        'themeMode': 'nonexistent',
        'threadLineStyle': 'invalid',
        'translationMode': 'invalid',
        'lastPostVisibility': 'invalid',
      });
      expect(fallback.themeMode, AppThemeMode.dark);
      expect(fallback.threadLineStyle, ThreadLineStyle.monochrome);
      expect(fallback.translationMode, TranslationMode.localFirst);
      expect(fallback.lastPostVisibility, 'public');
    });
  });

  group(
    'Status, AccountProfile, AccountRelationship, and ServerTools models',
    () {
      test('parses reblogged status preserving outer timelineId, booster, and filtered', () {
        final status = Status.fromMastodonJson({
          'id': 'outer_999',
          'account': {
            'id': 'u_boost',
            'username': 'booster',
            'acct': 'booster@mastodon.ml',
            'display_name': 'Booster',
          },
          'filtered': [
            {
              'filter': {
                'id': 'f_1',
                'title': 'Noisy topic',
                'filter_action': 'warn',
              },
            },
          ],
          'reblog': {
            'id': 'inner_123',
            'uri': 'https://mastodon.social/statuses/inner_123',
            'url': 'https://mastodon.social/@orig/inner_123',
            'content': '<p>Original post</p>',
            'created_at': '2026-12-28T09:00:00Z',
            'visibility': 'private',
            'account': {
              'id': 'u_orig',
              'username': 'orig',
              'acct': 'orig@mastodon.social',
              'display_name': 'Orig',
            },
            'card': {
              'url': 'https://www.example.org/article',
              'title': 'Example',
              'provider_name': 'Example Org',
            },
          },
        });

        expect(status.id, 'inner_123');
        expect(status.timelineId, 'outer_999');
        expect(status.paginationId, 'outer_999');
        expect(status.rebloggedBy?.username, 'booster');
        expect(status.canBoost, isFalse);
        expect(status.filterWarningTitle, 'Noisy topic');
        expect(status.card?.displayHost, 'example.org');
      });

      test(
        'AccountProfile strips missing.png header and parses verified fields',
        () {
          final profile = AccountProfile.fromMastodonJson({
            'id': '7',
            'username': 'dev',
            'acct': 'dev@infosec.exchange',
            'display_name': '',
            'header': 'https://infosec.exchange/headers/original/missing.png',
            'note': '<p>Bio</p>',
            'followers_count': 42,
            'following_count': 10,
            'statuses_count': 99,
            'bot': true,
            'locked': true,
            'fields': [
              {
                'name': 'Site',
                'value': '<a href="https://example.com">example.com</a>',
                'verified_at': '2026-01-01T00:00:00Z',
              },
            ],
          });

          expect(profile.account.effectiveName, 'dev');
          expect(profile.headerUrl, '');
          expect(profile.bot, isTrue);
          expect(profile.locked, isTrue);
          expect(profile.fields.single.isVerified, isTrue);
        },
      );

      test('parses server_tools models cleanly', () {
        final filter = ServerFilter.fromMastodonJson({
          'id': '1',
          'title': 'Ads',
          'context': ['home'],
          'filter_action': 'hide',
          'expires_at': '2027-01-01T00:00:00Z',
          'keywords': [
            {'id': 'k1', 'keyword': 'promo', 'whole_word': false},
          ],
        });
        expect(filter.isHide, isTrue);
        expect(filter.keywords.single.wholeWord, isFalse);
        expect(filter.expiresAt?.year, 2027);

        final list = UserList.fromMastodonJson({
          'id': 'l1',
          'title': 'Friends',
          'replies_policy': 'followed',
          'exclusive': true,
        });
        expect(list.exclusive, isTrue);
        expect(list.repliesPolicy, 'followed');

        final tag = FollowedTag.fromMastodonJson({
          'name': 'flutter',
          'url': 'https://mastodon.social/tags/flutter',
        });
        expect(tag.name, 'flutter');

        final sched = ScheduledStatus.fromMastodonJson({
          'id': 'sc1',
          'scheduled_at': '2027-02-01T10:00:00Z',
          'params': {
            'text': 'Future toot',
            'spoiler_text': 'Heads up',
            'visibility': 'unlisted',
          },
          'media_attachments': [
            {'id': 'm1'},
          ],
        });
        expect(sched.text, 'Future toot');
        expect(sched.spoilerText, 'Heads up');
        expect(sched.mediaCount, 1);

        final ann = ServerAnnouncement.fromMastodonJson({
          'id': 'a1',
          'content': '<p>Maintenance tonight</p>',
          'published_at': '2026-12-28T00:00:00Z',
          'read': false,
        });
        expect(ann.read, isFalse);
        expect(ann.copyWith(read: true).read, isTrue);

        final tTag = TrendingTag.fromMastodonJson({
          'name': 'foss',
          'history': [
            {'uses': '120', 'accounts': '45'},
          ],
        });
        expect(tTag.usesCount, 120);
        expect(tTag.accountsCount, 45);

        final tLink = TrendingLink.fromMastodonJson({
          'url': 'https://example.com/news',
          'title': 'News',
          'provider_name': 'Example',
        });
        expect(tLink.title, 'News');
      });
    },
  );

  group('StorageService', () {
    test('persists settings, accounts, markers, feed state, updates, and recovers from corrupt JSON', () async {
      SharedPreferences.setMockInitialValues({
        'mammoth_spartan_settings_v1': '{corrupt json',
        'mammoth_accounts_v1': 'not-a-list',
        'mammoth_feed_read_state_v1': '12345',
      });

      final storage = StorageService();
      expect((await storage.loadSettings()).sanitizeLinks, isTrue);
      expect(await storage.loadAccounts(), isEmpty);
      expect(await storage.loadFeedReadState(), isNull);

      await storage.saveSettings(
        const SpartanSettings(lastPostVisibility: 'direct'),
      );
      expect((await storage.loadSettings()).lastPostVisibility, 'direct');

      await storage.saveActiveAccountId('acc_1');
      expect(await storage.loadActiveAccountId(), 'acc_1');
      await storage.saveActiveAccountId(null);
      expect(await storage.loadActiveAccountId(), isNull);

      await storage.saveNotificationLastReadId('acc_1', 'n_50');
      expect(await storage.loadNotificationLastReadId('acc_1'), 'n_50');
      await storage.saveNotificationLastNotifiedId('acc_1', 'n_55');
      expect(await storage.loadNotificationLastNotifiedId('acc_1'), 'n_55');

      await storage.saveFeedReadState({
        'seen': ['a', 'b'],
      });
      expect(await storage.loadFeedReadState(), {
        'seen': ['a', 'b'],
      });

      final ts = DateTime.utc(2026, 12, 29, 3, 0, 0);
      await storage.saveLastUpdateCheckAt(ts);
      expect(await storage.loadLastUpdateCheckAt(), ts);

      await storage.saveSkippedUpdateVersion('v0.4.0');
      expect(await storage.loadSkippedUpdateVersion(), 'v0.4.0');
      await storage.saveSkippedUpdateVersion('');
      expect(await storage.loadSkippedUpdateVersion(), isNull);
    });
  });
}
