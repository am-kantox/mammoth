import 'package:material_ui/material_ui.dart';

import '../../core/link_sanitizer.dart';
import '../../l10n/app_localizations.dart';
import '../../models/account.dart';
import '../../models/settings.dart';
import '../../models/status.dart';
import '../../services/mastodon_client.dart';
import '../../state/app_state.dart';
import '../../theme/mammoth_theme.dart';
import '../../widgets/handle_name_text.dart';
import '../../widgets/mobile_gestures.dart';
import '../../widgets/post_body.dart';
import '../compose_screen.dart';
import '../search_screen.dart';
import '../settings_screen.dart';
import '../thread_screen.dart';
import 'conversations_screen.dart';

/// Interactive, plain-language Help screen under Tools.
///
/// Each feature card describes a capability in plain language and provides:
/// - `♻`: toggles or cycles the respective live setting immediately, and
/// - `❓`: opens the respective screen or a live interactive demonstration.
class InteractiveHelpScreen extends StatelessWidget {
  const InteractiveHelpScreen({
    super.key,
    required this.appState,
    this.clientFactory,
  });

  final AppState appState;
  final MastodonClient Function(Account account)? clientFactory;

  void _openWithDemoTip(
    BuildContext context, {
    required Widget screen,
    required String demoTip,
  }) {
    MammothHaptics.selection();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(duration: const Duration(seconds: 5), content: Text(demoTip)),
      );
  }

  void _openGestureSandbox(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    MammothHaptics.selection();

    final sampleStatus = Status(
      id: 'help_sandbox_1',
      uri: 'https://mastodon.social/@mammoth/help',
      url: 'https://mastodon.social/@mammoth/help',
      account: const StatusAccount(
        id: 'u_help',
        username: 'mammoth',
        acct: 'mammoth@mastodon.social',
        displayName: 'Mammoth Demo',
      ),
      contentHtml: '<p>${l10n.helpGesturesSandboxHint}</p>',
      createdAt: DateTime.now(),
    );

    showMammothBottomSheet<void>(
      context: context,
      builder: (sheetCtx) {
        var lastAction = '';
        var favourited = false;
        var bookmarked = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.helpGesturesTitle,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.helpGesturesSandboxHint,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SwipeActionTile(
                      itemKey: const ValueKey('help_sandbox_swipe'),
                      startAction: SwipeActionConfig(
                        icon: Icons.reply_rounded,
                        color: palette.accent,
                        label: l10n.reply,
                      ),
                      onStartAction: () async {
                        setSheetState(() => lastAction = '→ ${l10n.reply}');
                      },
                      endAction: SwipeActionConfig(
                        icon: bookmarked
                            ? Icons.bookmark_remove_outlined
                            : Icons.bookmark_add_outlined,
                        color: palette.bookmark,
                        label: l10n.bookmark,
                      ),
                      onEndAction: () async {
                        setSheetState(() {
                          bookmarked = !bookmarked;
                          lastAction = '← ${l10n.bookmark}';
                        });
                      },
                      child: Card(
                        key: const Key('help_sandbox_card'),
                        child: DoubleTapHeartOverlay(
                          onDoubleTap: () {
                            setSheetState(() {
                              favourited = !favourited;
                              lastAction = '♥ ${l10n.favourite}';
                            });
                          },
                          onLongPress: () {
                            setSheetState(() => lastAction = '⋯ ${l10n.share}');
                            showPostActionsSheet(
                              context: ctx,
                              status: sampleStatus,
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text(
                                      'Mammoth Demo',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const Spacer(),
                                    Icon(
                                      favourited
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_outline_rounded,
                                      size: 18,
                                      color: favourited
                                          ? palette.star
                                          : palette.textSecondary,
                                    ),
                                    const SizedBox(width: 8),
                                    Icon(
                                      bookmarked
                                          ? Icons.bookmark_rounded
                                          : Icons.bookmark_outline_rounded,
                                      size: 18,
                                      color: bookmarked
                                          ? palette.bookmark
                                          : palette.textSecondary,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(l10n.helpGesturesSandboxHint),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (lastAction.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Chip(
                        key: const Key('help_sandbox_result'),
                        label: Text(lastAction),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _openLinkSanitizerDemo(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    const dirtyUrl =
        'https://example.social/@alice/123?utm_source=feed&fbclid=abc123&si=xyz&page=2';
    final cleanUrl = LinkSanitizer.sanitizeUrl(dirtyUrl);
    MammothHaptics.selection();

    showMammothBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.helpSanitizeTitle,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.helpBefore,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: palette.surfaceElevated,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.border),
                ),
                child: const Text(
                  dirtyUrl,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                l10n.helpAfter,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
              const SizedBox(height: 4),
              Container(
                key: const Key('help_sanitize_demo_after'),
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: palette.accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: palette.accent),
                ),
                child: Text(
                  cleanUrl,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: palette.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(sheetCtx).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SettingsScreen(appState: appState),
                      ),
                    );
                  },
                  child: Text(l10n.helpOpenSettings),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openHandleEmojiDemo(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    const sampleName = 'Alice 🇺🇦 🏳️‍🌈 🚀 :foo-bar-baz:';
    MammothHaptics.selection();

    showMammothBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => ListenableBuilder(
        listenable: appState,
        builder: (ctx, _) {
          final currentMode = appState.settings.handleEmojiMode;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.helpHandleEmojisTitle,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.helpHandleEmojisDesc,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.38,
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        key: const Key('help_emoji_demo_commonOnly'),
                        selected: currentMode == HandleEmojiMode.commonOnly,
                        showCheckmark: false,
                        label: Text(l10n.handleEmojiCommonOnly),
                        onSelected: (_) => appState.setHandleEmojiMode(
                          HandleEmojiMode.commonOnly,
                        ),
                      ),
                      ChoiceChip(
                        key: const Key('help_emoji_demo_all'),
                        selected: currentMode == HandleEmojiMode.all,
                        showCheckmark: false,
                        label: Text(l10n.handleEmojiAll),
                        onSelected: (_) =>
                            appState.setHandleEmojiMode(HandleEmojiMode.all),
                      ),
                      ChoiceChip(
                        key: const Key('help_emoji_demo_spartan'),
                        selected: currentMode == HandleEmojiMode.spartan,
                        showCheckmark: false,
                        label: Text(l10n.handleEmojiSpartan),
                        onSelected: (_) => appState.setHandleEmojiMode(
                          HandleEmojiMode.spartan,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('help_emoji_demo_preview'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.border),
                    ),
                    child: HandleNameText(
                      sampleName,
                      modeOverride: currentMode,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SettingsScreen(appState: appState),
                          ),
                        );
                      },
                      child: Text(l10n.helpOpenSettings),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _openSampleThreadDemo(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final sample = AppState.buildSampleThread();
    _openWithDemoTip(
      context,
      screen: ThreadScreen(
        appState: appState,
        focalStatus: sample.focal,
        initialContext: sample.context,
        isSample: true,
      ),
      demoTip: l10n.helpDemoThreadTip,
    );
  }

  void _openLongPostDemo(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final palette = MammothPalette.of(context);
    MammothHaptics.selection();

    final sampleStatus = Status(
      id: 'help_long_post_demo',
      uri: 'https://mastodon.social/@mammoth/long-post-demo',
      url: 'https://mastodon.social/@mammoth/long-post-demo',
      account: const StatusAccount(
        id: 'u_help',
        username: 'mammoth',
        acct: 'mammoth@mastodon.social',
        displayName: 'Mammoth Demo',
      ),
      contentHtml:
          '<p>Paragraph 1: Mammoth keeps your timeline tidy by folding long '
          'ActivityPub posts and essays once they pass your configured symbol '
          'threshold, so a single multi-paragraph post never pushes the rest '
          'of the conversation off screen.</p>'
          '<p>Paragraph 2: Formatting such as <strong>bold text</strong>, '
          '<em>italics</em>, and sanitized links remain fully interactive even '
          'while the post is collapsed to its opening paragraphs.</p>'
          '<p>Paragraph 3: When you tap “▸ ${l10n.readMore}”, the remaining '
          'paragraphs open smoothly in place without leaving the timeline or '
          'losing your scroll position.</p>'
          '<p>Paragraph 4: You can tune both the symbol limit (N, or 0 to '
          'disable collapsing) and the number of preview paragraphs (M) in '
          'Settings at any time, and every feed updates immediately.</p>'
          '<p>Paragraph 5: Even long single-paragraph walls of text are '
          'trimmed cleanly on a word boundary so nothing slips through.</p>',
      createdAt: DateTime.now(),
    );

    showMammothBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => ListenableBuilder(
        listenable: appState,
        builder: (ctx, _) {
          final s = appState.settings;
          final effectiveChars = s.longPostCharThreshold > 0
              ? s.longPostCharThreshold
              : 300;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.helpLongPostsTitle,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.helpLongPostsDemoHint,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('help_long_posts_demo_card'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: palette.border),
                    ),
                    child: PostBody(
                      status: sampleStatus,
                      sanitizeLinks: s.sanitizeLinks,
                      longPostCharThreshold: effectiveChars,
                      longPostPreviewParagraphs: s.longPostPreviewParagraphs,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(sheetCtx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SettingsScreen(appState: appState),
                          ),
                        );
                      },
                      child: Text(l10n.helpOpenSettings),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _notifySettingChanged(BuildContext context, String title, String value) {
    MammothHaptics.light();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('$title: $value'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final l10n = AppLocalizations.of(context);
        final palette = MammothPalette.of(context);
        final settings = appState.settings;

        String themeLabel(AppThemeMode mode) => switch (mode) {
          AppThemeMode.dark => l10n.themeDark,
          AppThemeMode.light => l10n.themeLight,
          AppThemeMode.system => l10n.themeSystem,
        };

        String threadLinesLabel(ThreadLineStyle style) => switch (style) {
          ThreadLineStyle.monochrome => l10n.threadLinesMonochrome,
          ThreadLineStyle.colored => l10n.threadLinesColored,
          ThreadLineStyle.none => l10n.threadLinesNone,
        };

        String translationLabel(TranslationMode mode) => switch (mode) {
          TranslationMode.localFirst => l10n.translationLocalFirst,
          TranslationMode.localOnly => l10n.translationLocalOnly,
          TranslationMode.instance => l10n.translationInstance,
        };

        String visibilityLabel(String v) => switch (v) {
          'unlisted' => l10n.visibilityUnlisted,
          'private' => l10n.visibilityFollowers,
          'direct' => l10n.visibilityDirect,
          _ => l10n.visibilityPublic,
        };

        String handleEmojiLabel(HandleEmojiMode mode) => switch (mode) {
          HandleEmojiMode.commonOnly => l10n.handleEmojiCommonOnly,
          HandleEmojiMode.all => l10n.handleEmojiAll,
          HandleEmojiMode.spartan => l10n.handleEmojiSpartan,
        };

        final cards = <_HelpFeatureItem>[
          _HelpFeatureItem(
            id: 'gestures',
            icon: Icons.touch_app_rounded,
            title: l10n.helpGesturesTitle,
            description: l10n.helpGesturesDesc,
            onDemo: () => _openGestureSandbox(context),
          ),
          _HelpFeatureItem(
            id: 'replies',
            icon: Icons.forum_outlined,
            title: l10n.helpRepliesTitle,
            description: l10n.helpRepliesDesc,
            stateLabel: settings.showRepliesInFeed
                ? l10n.helpStateOn
                : l10n.helpStateOff,
            isActive: settings.showRepliesInFeed,
            onToggleSetting: () {
              final next = !settings.showRepliesInFeed;
              appState.setShowRepliesInFeed(next);
              _notifySettingChanged(
                context,
                l10n.helpRepliesTitle,
                next ? l10n.helpStateOn : l10n.helpStateOff,
              );
            },
            onDemo: () => _openSampleThreadDemo(context),
          ),
          _HelpFeatureItem(
            id: 'thread_lines',
            icon: Icons.account_tree_outlined,
            title: l10n.helpThreadLinesTitle,
            description: l10n.helpThreadLinesDesc,
            stateLabel: threadLinesLabel(settings.threadLineStyle),
            isActive: settings.threadLineStyle != ThreadLineStyle.none,
            onToggleSetting: () {
              const all = ThreadLineStyle.values;
              final next =
                  all[(all.indexOf(settings.threadLineStyle) + 1) % all.length];
              appState.setThreadLineStyle(next);
              _notifySettingChanged(
                context,
                l10n.helpThreadLinesTitle,
                threadLinesLabel(next),
              );
            },
            onDemo: () => _openSampleThreadDemo(context),
          ),
          _HelpFeatureItem(
            id: 'long_posts',
            icon: Icons.unfold_more_rounded,
            title: l10n.helpLongPostsTitle,
            description: l10n.helpLongPostsDesc,
            stateLabel: settings.longPostCharThreshold == 0
                ? l10n.helpStateOff
                : '${settings.longPostCharThreshold} · ${settings.longPostPreviewParagraphs}¶',
            isActive: settings.longPostCharThreshold > 0,
            onToggleSetting: () {
              const presets = [
                (chars: 500, paragraphs: 2),
                (chars: 300, paragraphs: 1),
                (chars: 800, paragraphs: 3),
                (chars: 0, paragraphs: 2),
              ];
              final currentIdx = presets.indexWhere(
                (p) =>
                    p.chars == settings.longPostCharThreshold &&
                    (p.chars == 0 ||
                        p.paragraphs == settings.longPostPreviewParagraphs),
              );
              final next = presets[(currentIdx + 1) % presets.length];
              appState.setLongPostCharThreshold(next.chars);
              if (next.chars > 0) {
                appState.setLongPostPreviewParagraphs(next.paragraphs);
              }
              final nextLabel = next.chars == 0
                  ? l10n.helpStateOff
                  : '${next.chars} · ${next.paragraphs}¶';
              _notifySettingChanged(
                context,
                l10n.helpLongPostsTitle,
                nextLabel,
              );
            },
            onDemo: () => _openLongPostDemo(context),
          ),
          _HelpFeatureItem(
            id: 'handle_emojis',
            icon: Icons.emoji_emotions_outlined,
            title: l10n.helpHandleEmojisTitle,
            description: l10n.helpHandleEmojisDesc,
            stateLabel: handleEmojiLabel(settings.handleEmojiMode),
            isActive: true,
            onToggleSetting: () {
              const all = HandleEmojiMode.values;
              final next =
                  all[(all.indexOf(settings.handleEmojiMode) + 1) % all.length];
              appState.setHandleEmojiMode(next);
              _notifySettingChanged(
                context,
                l10n.helpHandleEmojisTitle,
                handleEmojiLabel(next),
              );
            },
            onDemo: () => _openHandleEmojiDemo(context),
          ),
          _HelpFeatureItem(
            id: 'search',
            icon: Icons.search_rounded,
            title: l10n.helpSearchTitle,
            description: l10n.helpSearchDesc,
            onDemo: () => _openWithDemoTip(
              context,
              screen: SearchScreen(
                appState: appState,
                clientFactory: clientFactory,
              ),
              demoTip: l10n.helpDemoSearchTip,
            ),
          ),
          _HelpFeatureItem(
            id: 'sanitize',
            icon: Icons.link_off_rounded,
            title: l10n.helpSanitizeTitle,
            description: l10n.helpSanitizeDesc,
            stateLabel: settings.sanitizeLinks
                ? l10n.helpStateOn
                : l10n.helpStateOff,
            isActive: settings.sanitizeLinks,
            onToggleSetting: () {
              final next = !settings.sanitizeLinks;
              appState.setSanitizeLinks(next);
              _notifySettingChanged(
                context,
                l10n.helpSanitizeTitle,
                next ? l10n.helpStateOn : l10n.helpStateOff,
              );
            },
            onDemo: () => _openLinkSanitizerDemo(context),
          ),
          _HelpFeatureItem(
            id: 'exif',
            icon: Icons.no_photography_outlined,
            title: l10n.helpExifTitle,
            description: l10n.helpExifDesc,
            stateLabel: settings.stripExif
                ? l10n.helpStateOn
                : l10n.helpStateOff,
            isActive: settings.stripExif,
            onToggleSetting: () {
              final next = !settings.stripExif;
              appState.setStripExif(next);
              _notifySettingChanged(
                context,
                l10n.helpExifTitle,
                next ? l10n.helpStateOn : l10n.helpStateOff,
              );
            },
            onDemo: () => _openWithDemoTip(
              context,
              screen: SettingsScreen(appState: appState),
              demoTip: l10n.helpDemoSettingsTip,
            ),
          ),
          _HelpFeatureItem(
            id: 'translate',
            icon: Icons.translate_rounded,
            title: l10n.helpTranslateTitle,
            description: l10n.helpTranslateDesc,
            stateLabel: translationLabel(settings.translationMode),
            isActive: true,
            onToggleSetting: () {
              const all = TranslationMode.values;
              final next =
                  all[(all.indexOf(settings.translationMode) + 1) % all.length];
              appState.setTranslationMode(next);
              _notifySettingChanged(
                context,
                l10n.helpTranslateTitle,
                translationLabel(next),
              );
            },
            onDemo: () => _openWithDemoTip(
              context,
              screen: SettingsScreen(appState: appState),
              demoTip: l10n.helpDemoSettingsTip,
            ),
          ),
          _HelpFeatureItem(
            id: 'theme',
            icon: Icons.palette_outlined,
            title: l10n.helpThemeTitle,
            description: l10n.helpThemeDesc,
            stateLabel: themeLabel(settings.themeMode),
            isActive: true,
            onToggleSetting: () {
              const all = AppThemeMode.values;
              final next =
                  all[(all.indexOf(settings.themeMode) + 1) % all.length];
              appState.setThemeMode(next);
              _notifySettingChanged(
                context,
                l10n.helpThemeTitle,
                themeLabel(next),
              );
            },
            onDemo: () => _openWithDemoTip(
              context,
              screen: SettingsScreen(appState: appState),
              demoTip: l10n.helpDemoSettingsTip,
            ),
          ),
          _HelpFeatureItem(
            id: 'compose',
            icon: Icons.edit_rounded,
            title: l10n.helpComposeTitle,
            description: l10n.helpComposeDesc,
            stateLabel: visibilityLabel(settings.lastPostVisibility),
            isActive: true,
            onToggleSetting: () {
              final idx = kValidPostVisibilities.indexOf(
                settings.lastPostVisibility,
              );
              final next =
                  kValidPostVisibilities[(idx + 1) %
                      kValidPostVisibilities.length];
              appState.setLastPostVisibility(next);
              _notifySettingChanged(
                context,
                l10n.helpComposeTitle,
                visibilityLabel(next),
              );
            },
            onDemo: () => _openWithDemoTip(
              context,
              screen: ComposeScreen(
                appState: appState,
                clientFactory: clientFactory,
              ),
              demoTip: l10n.helpDemoComposeTip,
            ),
          ),
          _HelpFeatureItem(
            id: 'dm',
            icon: Icons.lock_outline_rounded,
            title: l10n.helpDmTitle,
            description: l10n.helpDmDesc,
            onDemo: () => _openWithDemoTip(
              context,
              screen: ConversationsScreen(
                appState: appState,
                clientFactory: clientFactory,
              ),
              demoTip: l10n.helpDemoDmTip,
            ),
          ),
        ];

        return Scaffold(
          appBar: AppBar(title: Text(l10n.toolHelp)),
          body: ListView.separated(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
            itemCount: cards.length + 1,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              if (index == 0) {
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: palette.surfaceElevated.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: palette.border),
                  ),
                  child: Text(
                    l10n.helpIntro,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: palette.textSecondary,
                    ),
                  ),
                );
              }
              final item = cards[index - 1];
              return _HelpFeatureCard(item: item, palette: palette, l10n: l10n);
            },
          ),
        );
      },
    );
  }
}

class _HelpFeatureItem {
  const _HelpFeatureItem({
    required this.id,
    required this.icon,
    required this.title,
    required this.description,
    required this.onDemo,
    this.onToggleSetting,
    this.stateLabel,
    this.isActive = false,
  });

  final String id;
  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onToggleSetting;
  final VoidCallback onDemo;
  final String? stateLabel;
  final bool isActive;
}

class _HelpFeatureCard extends StatelessWidget {
  const _HelpFeatureCard({
    required this.item,
    required this.palette,
    required this.l10n,
  });

  final _HelpFeatureItem item;
  final MammothPalette palette;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: Key('help_card_${item.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(item.icon, size: 20, color: palette.accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (item.stateLabel != null)
                  Container(
                    key: Key('help_state_${item.id}'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: item.isActive
                          ? palette.accent.withValues(alpha: 0.16)
                          : palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: item.isActive ? palette.accent : palette.border,
                      ),
                    ),
                    child: Text(
                      item.stateLabel!,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: item.isActive
                            ? palette.accent
                            : palette.textSecondary,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              item.description,
              style: TextStyle(
                fontSize: 13,
                height: 1.38,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (item.onToggleSetting != null) ...[
                  Tooltip(
                    message: l10n.helpToggleTooltip,
                    child: InkWell(
                      key: Key('help_toggle_${item.id}'),
                      borderRadius: BorderRadius.circular(18),
                      onTap: item.onToggleSetting,
                      child: Container(
                        width: 38,
                        height: 36,
                        decoration: BoxDecoration(
                          color: item.isActive
                              ? palette.accent.withValues(alpha: 0.16)
                              : palette.surface,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: item.isActive
                                ? palette.accent
                                : palette.border,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '♻',
                          style: TextStyle(
                            fontSize: 16,
                            color: item.isActive
                                ? palette.accent
                                : palette.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Tooltip(
                  message: l10n.helpDemoTooltip,
                  child: InkWell(
                    key: Key('help_demo_${item.id}'),
                    borderRadius: BorderRadius.circular(18),
                    onTap: item.onDemo,
                    child: Container(
                      width: 38,
                      height: 36,
                      decoration: BoxDecoration(
                        color: palette.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: palette.border),
                      ),
                      alignment: Alignment.center,
                      child: const Text('❓', style: TextStyle(fontSize: 15)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
