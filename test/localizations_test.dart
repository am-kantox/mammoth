import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mammoth/l10n/app_localizations.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';

void main() {
  test('every supported locale carries exactly the same translation keys as English', () {
    final englishKeys = AppLocalizations.keysFor('en');
    expect(englishKeys, isNotEmpty);

    for (final locale in kSupportedLocales) {
      final code = locale.languageCode;
      final keys = AppLocalizations.keysFor(code);
      expect(keys, isNotEmpty, reason: 'locale $code has no strings');
      // A missing key would silently fall back to English at render time, so
      // catch it here instead.
      expect(
        englishKeys.difference(keys),
        isEmpty,
        reason: 'locale $code is missing keys: ${englishKeys.difference(keys)}',
      );
      expect(
        keys.difference(englishKeys),
        isEmpty,
        reason:
            'locale $code has keys absent from English: '
            '${keys.difference(englishKeys)}',
      );
    }
  });

  test('AppLocalizations provides translations for EN, RU, DE, ES, and CA', () {
    const expectedSettings = {
      'en': 'Settings',
      'ru': 'Настройки',
      'de': 'Einstellungen',
      'es': 'Ajustes',
      'ca': 'Configuració',
    };
    const expectedLoading = {
      'en': '⌛ Loading…',
      'ru': '⌛ Загрузка…',
      'de': '⌛ Laden…',
      'es': '⌛ Cargando…',
      'ca': '⌛ Carregant…',
    };

    for (final locale in kSupportedLocales) {
      final l10n = AppLocalizations(locale);
      final code = locale.languageCode;
      expect(l10n.settings, expectedSettings[code]);
      expect(l10n.imageLoading, expectedLoading[code]);
      expect(l10n.tabTimeline, isNotEmpty);
      expect(l10n.tabNotifications, isNotEmpty);
      expect(l10n.tabTools, isNotEmpty);
      expect(l10n.translation, isNotEmpty);
      expect(l10n.visibilityPublic, isNotEmpty);
      expect(l10n.visibilityUnlisted, isNotEmpty);
      expect(l10n.visibilityFollowers, isNotEmpty);
      expect(l10n.visibilityDirect, isNotEmpty);
      expect(l10n.userNotes, isNotEmpty);
      expect(l10n.addNote, isNotEmpty);
      expect(l10n.serverTools, isNotEmpty);
      expect(l10n.toolFilters, isNotEmpty);
      expect(l10n.toolLists, isNotEmpty);
      expect(l10n.toolFollowedTags, isNotEmpty);
      expect(l10n.toolModeration, isNotEmpty);
      expect(l10n.toolFavourites, isNotEmpty);
      expect(l10n.toolFollowRequests, isNotEmpty);
      expect(l10n.toolScheduledPosts, isNotEmpty);
      expect(l10n.toolAnnouncements, isNotEmpty);
      expect(l10n.toolTrending, isNotEmpty);
    }
  });

  testWidgets(
    'Switching interface language updates SettingsScreen live across RU, DE, ES, CA',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appState = AppState();
      await appState.init();

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: appState,
          builder: (context, _) {
            final resolved = AppLocalizations.resolveLocale(
              appState.settings.interfaceLanguage,
              const Locale('en'),
            );
            return AppLocalizationsScope(
              localizations: AppLocalizations(resolved),
              child: MaterialApp(
                theme: buildMammothTheme(brightness: Brightness.dark),
                home: SettingsScreen(appState: appState),
              ),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Settings'), findsOneWidget);

      await appState.setInterfaceLanguage('ru');
      await tester.pumpAndSettle();
      expect(find.text('Настройки'), findsOneWidget);
      expect(find.text('Язык интерфейса'), findsOneWidget);

      await appState.setInterfaceLanguage('de');
      await tester.pumpAndSettle();
      expect(find.text('Einstellungen'), findsOneWidget);
      expect(find.text('Oberflächensprache'), findsOneWidget);

      await appState.setInterfaceLanguage('es');
      await tester.pumpAndSettle();
      expect(find.text('Ajustes'), findsOneWidget);
      expect(find.text('Idioma de la interfaz'), findsOneWidget);

      await appState.setInterfaceLanguage('ca');
      await tester.pumpAndSettle();
      expect(find.text('Configuració'), findsOneWidget);
      expect(find.text('Idioma de la interfície'), findsOneWidget);
    },
  );
}
