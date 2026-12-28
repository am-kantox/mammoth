import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme/mammoth_theme.dart';

/// Intentionally spartan settings screen: only link sanitization and EXIF stripping.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final settings = appState.settings;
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
                      subtitle: const Text(
                        'Strip tracking parameters (utm_*, fbclid, gclid, yclid, si, igsh, ref, …) when opening, sharing, or posting links.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                      value: settings.sanitizeLinks,
                      onChanged: appState.setSanitizeLinks,
                    ),
                    const Divider(),
                    SwitchListTile(
                      key: const Key('setting_strip_exif'),
                      title: const Text('Strip EXIF from uploaded photos'),
                      subtitle: const Text(
                        'Losslessly remove EXIF, GPS, XMP, and IPTC metadata from JPEG, PNG, and WebP images before upload.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: MammothColors.textSecondary,
                        ),
                      ),
                      value: settings.stripExif,
                      onChanged: appState.setStripExif,
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
