import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';
import 'screens/home_shell.dart';
import 'state/app_state.dart';
import 'theme/mammoth_theme.dart';
import 'widgets/post_body.dart';

class MammothApp extends StatelessWidget {
  const MammothApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: appState,
      builder: (context, _) {
        final settings = appState.settings;
        final accent = Color(settings.accentColorValue);
        final resolvedLocale = AppLocalizations.resolveLocale(
          settings.interfaceLanguage,
          View.maybeOf(context)?.platformDispatcher.locale,
        );
        return AppLocalizationsScope(
          localizations: AppLocalizations(resolvedLocale),
          child: PostDisplaySettingsScope(
            longPostCharThreshold: settings.longPostCharThreshold,
            longPostPreviewParagraphs: settings.longPostPreviewParagraphs,
            handleEmojiMode: settings.handleEmojiMode,
            child: MaterialApp(
              title: 'Mammoth',
              debugShowCheckedModeBanner: false,
              themeMode: toFlutterThemeMode(settings.themeMode),
              theme: buildMammothTheme(
                brightness: Brightness.light,
                accentColor: accent,
                threadLineStyle: settings.threadLineStyle,
              ),
              darkTheme: buildMammothTheme(
                brightness: Brightness.dark,
                accentColor: accent,
                threadLineStyle: settings.threadLineStyle,
              ),
              home: HomeShell(appState: appState),
            ),
          ),
        );
      },
    );
  }
}
