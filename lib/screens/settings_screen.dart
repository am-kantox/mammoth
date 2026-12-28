import 'package:material_ui/material_ui.dart';

import '../models/settings.dart';
import '../services/translation_service.dart';
import '../services/update_service.dart';
import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';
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
  bool _checkingUpdate = false;

  @override
  void initState() {
    super.initState();
    _updateService = widget.updateService ?? UpdateService();
    _endpointController = TextEditingController(
      text: widget.appState.settings.localTranslationEndpoint,
    );
  }

  @override
  void dispose() {
    _endpointController.dispose();
    super.dispose();
  }

  Future<void> _checkNow() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final update = await _updateService.checkForUpdate(force: true);
      if (!mounted) return;
      if (update == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Mammoth v${_updateService.currentVersion} is up to date.',
            ),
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

        return Scaffold(
          appBar: AppBar(title: const Text('Settings')),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      key: const Key('setting_sanitize_links'),
                      title: const Text('Sanitize links'),
                      subtitle: Text(
                        'Strip tracking parameters (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) when opening, sharing, or posting links.',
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
                      title: const Text('Strip EXIF from uploaded photos'),
                      subtitle: Text(
                        'Losslessly remove EXIF, GPS, XMP, and IPTC metadata from JPEG, PNG, and WebP images before upload.',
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
                      const Text(
                        'Theme',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<AppThemeMode>(
                          key: const Key('setting_theme_mode'),
                          segments: const [
                            ButtonSegment(
                              value: AppThemeMode.dark,
                              label: Text('Dark'),
                              icon: Icon(Icons.dark_mode_outlined, size: 16),
                            ),
                            ButtonSegment(
                              value: AppThemeMode.light,
                              label: Text('Light'),
                              icon: Icon(Icons.light_mode_outlined, size: 16),
                            ),
                            ButtonSegment(
                              value: AppThemeMode.system,
                              label: Text('System'),
                              icon: Icon(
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
                      const Text(
                        'Main color',
                        style: TextStyle(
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
                      const Text(
                        'Thread lines',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<ThreadLineStyle>(
                          key: const Key('setting_thread_lines'),
                          segments: const [
                            ButtonSegment(
                              value: ThreadLineStyle.monochrome,
                              label: Text('B&W'),
                            ),
                            ButtonSegment(
                              value: ThreadLineStyle.colored,
                              label: Text('Colored'),
                            ),
                            ButtonSegment(
                              value: ThreadLineStyle.none,
                              label: Text('None'),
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
                      const Text(
                        'Translation',
                        style: TextStyle(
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
                          segments: const [
                            ButtonSegment(
                              value: TranslationMode.localFirst,
                              label: Text('Local first'),
                            ),
                            ButtonSegment(
                              value: TranslationMode.localOnly,
                              label: Text('Local only'),
                            ),
                            ButtonSegment(
                              value: TranslationMode.instance,
                              label: Text('Instance'),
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
                              (l) => l.code == settings.translationTargetLanguage,
                            )
                            ? settings.translationTargetLanguage
                            : 'en',
                        decoration: const InputDecoration(
                          labelText: 'Default target language',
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
                          decoration: const InputDecoration(
                            labelText: 'Local endpoint (LibreTranslate / Ollama)',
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
                child: ListTile(
                  key: const Key('setting_check_updates'),
                  leading: const Icon(Icons.system_update_outlined),
                  title: const Text('Check for updates'),
                  subtitle: Text(
                    'Mammoth v${_updateService.currentVersion} · checks GitHub Releases daily',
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
