import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../models/settings.dart';
import '../services/desktop_tray_service.dart';
import '../services/media_cache_service.dart';
import '../services/translation_service.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
import '../widgets/handle_name_text.dart';
import '../widgets/update_dialog.dart';

/// Intentionally spartan settings screen: privacy toggles + minimal appearance
/// + manual update check.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.appState, this.updateService});

  final AppState appState;
  final UpdateService? updateService;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final UpdateService _updateService;
  late final TextEditingController _endpointController;
  late final TextEditingController _pollMinutesController;
  late final TextEditingController _longPostCharsController;
  late final TextEditingController _longPostParagraphsController;
  bool _checkingUpdate = false;
  int? _cacheSizeBytes;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    _updateService = widget.updateService ?? UpdateService();
    _endpointController = TextEditingController(
      text: widget.appState.settings.localTranslationEndpoint,
    );
    _pollMinutesController = TextEditingController(
      text: '${widget.appState.settings.notificationPollMinutes}',
    );
    _longPostCharsController = TextEditingController(
      text: '${widget.appState.settings.longPostCharThreshold}',
    );
    _longPostParagraphsController = TextEditingController(
      text: '${widget.appState.settings.longPostPreviewParagraphs}',
    );
    _refreshCacheSize();
  }

  Future<void> _refreshCacheSize() async {
    final bytes = await MediaCacheService.instance.computeSizeBytes();
    if (mounted) {
      setState(() => _cacheSizeBytes = bytes);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _clearMediaCache() async {
    if (_clearingCache) return;
    setState(() => _clearingCache = true);
    try {
      await MediaCacheService.instance.clear();
      await _refreshCacheSize();
      if (mounted) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.mediaCacheCleared)));
      }
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  @override
  void dispose() {
    _endpointController.dispose();
    _pollMinutesController.dispose();
    _longPostCharsController.dispose();
    _longPostParagraphsController.dispose();
    super.dispose();
  }

  Future<void> _checkNow() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final update = await _updateService.checkForUpdate(force: true);
      if (!mounted) return;
      if (update == null) {
        final l10n = AppLocalizations.of(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(l10n.upToDateMessage(_updateService.currentVersion)),
          ),
        );
      } else {
        await showUpdateAvailableDialog(
          context,
          updateService: _updateService,
          update: update,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Update check failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = widget.appState;
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final settings = appState.settings;
        final palette = MammothPalette.of(context);
        final l10n = AppLocalizations.of(context);

        return Scaffold(
          appBar: AppBar(title: Text(l10n.settings)),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const Key('setting_sanitize_links'),
                      title: Text(l10n.sanitizeLinks),
                      subtitle: Text(
                        l10n.sanitizeLinksSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      value: settings.sanitizeLinks,
                      onChanged: appState.setSanitizeLinks,
                    ),
                    const Divider(),
                    SwitchListTile(
                      key: const Key('setting_strip_exif'),
                      title: Text(l10n.stripExif),
                      subtitle: Text(
                        l10n.stripExifSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      value: settings.stripExif,
                      onChanged: appState.setStripExif,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.interfaceLanguage,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        key: const Key('setting_interface_language'),
                        initialValue:
                            kInterfaceLanguageOptions.any(
                              (o) => o.code == settings.interfaceLanguage,
                            )
                            ? settings.interfaceLanguage
                            : '',
                        decoration: const InputDecoration(isDense: true),
                        items: [
                          for (final opt in kInterfaceLanguageOptions)
                            DropdownMenuItem(
                              value: opt.code,
                              child: Text(
                                opt.code.isEmpty
                                    ? l10n.systemDefault
                                    : opt.nativeLabel,
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            appState.setInterfaceLanguage(value);
                          }
                        },
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.theme,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<AppThemeMode>(
                          key: const Key('setting_theme_mode'),
                          segments: [
                            ButtonSegment(
                              value: AppThemeMode.dark,
                              label: Text(l10n.themeDark),
                              icon: const Icon(
                                Icons.dark_mode_outlined,
                                size: 16,
                              ),
                            ),
                            ButtonSegment(
                              value: AppThemeMode.light,
                              label: Text(l10n.themeLight),
                              icon: const Icon(
                                Icons.light_mode_outlined,
                                size: 16,
                              ),
                            ),
                            ButtonSegment(
                              value: AppThemeMode.system,
                              label: Text(l10n.themeSystem),
                              icon: const Icon(
                                Icons.brightness_auto_outlined,
                                size: 16,
                              ),
                            ),
                          ],
                          selected: {settings.themeMode},
                          onSelectionChanged: (set) =>
                              appState.setThemeMode(set.first),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.mainColor,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final option in kAccentColorOptions)
                            _AccentSwatch(
                              key: Key(
                                'setting_accent_${option.name.toLowerCase()}',
                              ),
                              option: option,
                              selected:
                                  settings.accentColorValue == option.argb,
                              onTap: () => appState.setAccentColor(option.argb),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.threadLines,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThreadLineStyle>(
                          key: const Key('setting_thread_lines'),
                          segments: [
                            ButtonSegment(
                              value: ThreadLineStyle.monochrome,
                              label: Text(l10n.threadLinesMonochrome),
                            ),
                            ButtonSegment(
                              value: ThreadLineStyle.colored,
                              label: Text(l10n.threadLinesColored),
                            ),
                            ButtonSegment(
                              value: ThreadLineStyle.none,
                              label: Text(l10n.threadLinesNone),
                            ),
                          ],
                          selected: {settings.threadLineStyle},
                          onSelectionChanged: (set) =>
                              appState.setThreadLineStyle(set.first),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.translation,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<TranslationMode>(
                          key: const Key('setting_translation_mode'),
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(
                              value: TranslationMode.localFirst,
                              label: Text(l10n.translationLocalFirst),
                            ),
                            ButtonSegment(
                              value: TranslationMode.localOnly,
                              label: Text(l10n.translationLocalOnly),
                            ),
                            ButtonSegment(
                              value: TranslationMode.instance,
                              label: Text(l10n.translationInstance),
                            ),
                          ],
                          selected: {settings.translationMode},
                          onSelectionChanged: (set) =>
                              appState.setTranslationMode(set.first),
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: const Key('setting_translation_lang'),
                        initialValue:
                            kTranslationLanguages.any(
                              (l) =>
                                  l.code == settings.translationTargetLanguage,
                            )
                            ? settings.translationTargetLanguage
                            : 'en',
                        decoration: InputDecoration(
                          labelText: l10n.defaultTargetLanguage,
                          isDense: true,
                        ),
                        items: [
                          for (final lang in kTranslationLanguages)
                            DropdownMenuItem(
                              value: lang.code,
                              child: Text(lang.displayLabel),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            appState.setTranslationTargetLanguage(value);
                          }
                        },
                      ),
                      if (settings.translationMode !=
                          TranslationMode.instance) ...[
                        const SizedBox(height: 12),
                        TextField(
                          key: const Key('setting_translation_endpoint'),
                          controller: _endpointController,
                          decoration: InputDecoration(
                            labelText: l10n.localEndpointLabel,
                            hintText: 'http://127.0.0.1:5000',
                            isDense: true,
                          ),
                          onSubmitted: appState.setLocalTranslationEndpoint,
                          onChanged: appState.setLocalTranslationEndpoint,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: DropdownButtonFormField<String>(
                    key: const Key('setting_default_visibility'),
                    initialValue: settings.lastPostVisibility,
                    decoration: const InputDecoration(
                      labelText: 'Default publication visibility',
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'public',
                        child: Text(l10n.visibilityPublic),
                      ),
                      DropdownMenuItem(
                        value: 'unlisted',
                        child: Text(l10n.visibilityUnlisted),
                      ),
                      DropdownMenuItem(
                        value: 'private',
                        child: Text(l10n.visibilityFollowers),
                      ),
                      DropdownMenuItem(
                        value: 'direct',
                        child: Text(l10n.visibilityDirect),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) {
                        appState.setLastPostVisibility(value);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Notification polling',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        settings.notificationPollMinutes == 0
                            ? 'Disabled (0 = never poll automatically)'
                            : 'Check every ${settings.notificationPollMinutes} min (0 = never)',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final mins in const [0, 5, 15, 30, 60])
                            ChoiceChip(
                              key: Key('setting_poll_preset_$mins'),
                              selected:
                                  settings.notificationPollMinutes == mins,
                              showCheckmark: false,
                              label: Text(mins == 0 ? 'Never (0)' : '${mins}m'),
                              onSelected: (_) {
                                _pollMinutesController.text = '$mins';
                                appState.setNotificationPollMinutes(mins);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('setting_notification_poll_minutes'),
                        controller: _pollMinutesController,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Polling interval (minutes, 0 = never)',
                          isDense: true,
                        ),
                        onSubmitted: (raw) {
                          final parsed = int.tryParse(raw.trim());
                          if (parsed != null && parsed >= 0) {
                            appState.setNotificationPollMinutes(parsed);
                          } else {
                            _pollMinutesController.text =
                                '${settings.notificationPollMinutes}';
                          }
                        },
                        onChanged: (raw) {
                          final parsed = int.tryParse(raw.trim());
                          if (parsed != null && parsed >= 0) {
                            appState.setNotificationPollMinutes(parsed);
                          }
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                key: const Key('setting_long_post_card'),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.longPosts,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.longPostsSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.longPostCharLimit,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final chars in const [0, 300, 500, 800, 1200])
                            ChoiceChip(
                              key: Key('setting_long_post_chars_$chars'),
                              selected: settings.longPostCharThreshold == chars,
                              showCheckmark: false,
                              label: Text(
                                chars == 0 ? l10n.longPostOff : '$chars',
                              ),
                              onSelected: (_) {
                                _longPostCharsController.text = '$chars';
                                appState.setLongPostCharThreshold(chars);
                              },
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('setting_long_post_chars_input'),
                        controller: _longPostCharsController,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: l10n.longPostCharLimit,
                          isDense: true,
                        ),
                        onSubmitted: (raw) {
                          final parsed = int.tryParse(raw.trim());
                          if (parsed != null && parsed >= 0) {
                            appState.setLongPostCharThreshold(parsed);
                          } else {
                            _longPostCharsController.text =
                                '${settings.longPostCharThreshold}';
                          }
                        },
                        onChanged: (raw) {
                          final parsed = int.tryParse(raw.trim());
                          if (parsed != null && parsed >= 0) {
                            appState.setLongPostCharThreshold(parsed);
                          }
                        },
                      ),
                      if (settings.longPostCharThreshold > 0) ...[
                        const SizedBox(height: 12),
                        Text(
                          l10n.longPostPreviewParagraphs,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final count in const [1, 2, 3, 4, 5])
                              ChoiceChip(
                                key: Key('setting_long_post_paragraphs_$count'),
                                selected:
                                    settings.longPostPreviewParagraphs == count,
                                showCheckmark: false,
                                label: Text('$count'),
                                onSelected: (_) {
                                  _longPostParagraphsController.text = '$count';
                                  appState.setLongPostPreviewParagraphs(count);
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          key: const Key('setting_long_post_paragraphs_input'),
                          controller: _longPostParagraphsController,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(
                            labelText: l10n.longPostPreviewParagraphs,
                            isDense: true,
                          ),
                          onSubmitted: (raw) {
                            final parsed = int.tryParse(raw.trim());
                            if (parsed != null && parsed >= 1) {
                              appState.setLongPostPreviewParagraphs(parsed);
                            } else {
                              _longPostParagraphsController.text =
                                  '${settings.longPostPreviewParagraphs}';
                            }
                          },
                          onChanged: (raw) {
                            final parsed = int.tryParse(raw.trim());
                            if (parsed != null && parsed >= 1) {
                              appState.setLongPostPreviewParagraphs(parsed);
                            }
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                key: const Key('setting_handle_emoji_card'),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.handleEmojis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.handleEmojisSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            key: const Key('setting_handle_emoji_commonOnly'),
                            selected:
                                settings.handleEmojiMode ==
                                HandleEmojiMode.commonOnly,
                            showCheckmark: false,
                            label: Text(l10n.handleEmojiCommonOnly),
                            onSelected: (_) => appState.setHandleEmojiMode(
                              HandleEmojiMode.commonOnly,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('setting_handle_emoji_all'),
                            selected:
                                settings.handleEmojiMode == HandleEmojiMode.all,
                            showCheckmark: false,
                            label: Text(l10n.handleEmojiAll),
                            onSelected: (_) => appState.setHandleEmojiMode(
                              HandleEmojiMode.all,
                            ),
                          ),
                          ChoiceChip(
                            key: const Key('setting_handle_emoji_spartan'),
                            selected:
                                settings.handleEmojiMode ==
                                HandleEmojiMode.spartan,
                            showCheckmark: false,
                            label: Text(l10n.handleEmojiSpartan),
                            onSelected: (_) => appState.setHandleEmojiMode(
                              HandleEmojiMode.spartan,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Container(
                        key: const Key('setting_handle_emoji_preview'),
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: palette.surfaceElevated,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: palette.border),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${l10n.handleEmojiPreview}: ',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.textSecondary,
                              ),
                            ),
                            Expanded(
                              child: HandleNameText(
                                'Alice 🇺🇦 🚀 :foo-bar-baz:',
                                modeOverride: settings.handleEmojiMode,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                key: const Key('setting_media_cache_card'),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              l10n.mediaCache,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (_cacheSizeBytes != null)
                            Text(
                              l10n.mediaCacheUsed(
                                _formatBytes(_cacheSizeBytes!),
                              ),
                              key: const Key('setting_cache_used_label'),
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.textSecondary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l10n.mediaCacheSubtitle,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.mediaCacheTtl,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: palette.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final days in const [0, 1, 3, 7, 14, 30])
                            ChoiceChip(
                              key: Key('setting_cache_ttl_$days'),
                              selected: settings.mediaCacheTtlDays == days,
                              showCheckmark: false,
                              label: Text(
                                days == 0 ? l10n.mediaCacheOff : '${days}d',
                              ),
                              onSelected: (_) async {
                                await appState.setMediaCacheTtlDays(days);
                                await _refreshCacheSize();
                              },
                            ),
                        ],
                      ),
                      if (settings.mediaCacheTtlDays > 0) ...[
                        const SizedBox(height: 10),
                        Text(
                          l10n.mediaCacheMaxSize,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final mb in const [50, 100, 200, 500, 1024])
                              ChoiceChip(
                                key: Key('setting_cache_max_$mb'),
                                selected: settings.mediaCacheMaxMb == mb,
                                showCheckmark: false,
                                label: Text(mb >= 1024 ? '1 GB' : '$mb MB'),
                                onSelected: (_) async {
                                  await appState.setMediaCacheMaxMb(mb);
                                  await _refreshCacheSize();
                                },
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          key: const Key('setting_cache_clear'),
                          onPressed: _clearingCache ? null : _clearMediaCache,
                          icon: _clearingCache
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(
                                  Icons.delete_sweep_outlined,
                                  size: 16,
                                ),
                          label: Text(l10n.clear),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  key: const Key('setting_check_updates'),
                  leading: const Icon(Icons.system_update_outlined),
                  title: Text(l10n.checkForUpdates),
                  subtitle: Text(
                    l10n.checkForUpdatesSubtitle(_updateService.currentVersion),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.textSecondary,
                    ),
                  ),
                  trailing: _checkingUpdate
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.chevron_right_rounded),
                  onTap: _checkingUpdate ? null : _checkNow,
                ),
              ),
              if (DesktopTrayService.isDesktopTraySupported) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    key: const Key('setting_quit_mammoth'),
                    leading: Icon(
                      Icons.power_settings_new_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      l10n.quitMammoth,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      l10n.quitMammothSubtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.textSecondary,
                      ),
                    ),
                    onTap: DesktopTrayService.quitApp,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AccentSwatch extends StatelessWidget {
  const _AccentSwatch({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });

  final AccentColorOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = MammothPalette.of(context);
    final color = Color(option.argb);
    return Tooltip(
      message: option.name,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: selected
                ? Border.all(color: palette.textPrimary, width: 2.5)
                : Border.all(color: palette.border, width: 1),
          ),
          child: selected
              ? const Icon(Icons.check_rounded, size: 18, color: Colors.black87)
              : null,
        ),
      ),
    );
  }
}
