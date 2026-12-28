import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mammoth/models/thread_node.dart';
import 'package:mammoth/screens/settings_screen.dart';
import 'package:mammoth/state/app_state.dart';
import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/thread_tree_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('ThreadTreeView collapses and expands nested reply branches', (
    tester,
  ) async {
    final sample = AppState.buildSampleThread();
    final tree = buildThreadTree(
      focalStatus: sample.focal,
      context: sample.context,
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(),
        home: Scaffold(
          body: ThreadTreeView(
            tree: tree,
            sanitizeLinks: true,
          ),
        ),
      ),
    );

    // Both top-level reply and nested child are initially visible.
    expect(find.text('Rachel Levieva'), findsWidgets);
    expect(find.text('Aleksei Matiushkin'), findsOneWidget);

    // Tap collapse chevron on s_r1 (Rachel Levieva's root reply).
    await tester.tap(find.byKey(const Key('collapse_toggle_s_r1')));
    await tester.pumpAndSettle();

    // Child replies are hidden and banner shows hidden reply count.
    expect(find.text('Aleksei Matiushkin'), findsNothing);
    expect(find.text('4 hidden replies — tap to expand'), findsOneWidget);

    // Tap the banner to expand again.
    await tester.tap(find.text('4 hidden replies — tap to expand'));
    await tester.pumpAndSettle();

    expect(find.text('Aleksei Matiushkin'), findsOneWidget);
  });

  testWidgets('SettingsScreen exposes only the two spartan privacy switches', (
    tester,
  ) async {
    final appState = AppState();
    await appState.init();

    await tester.pumpWidget(
      MaterialApp(
        theme: buildMammothTheme(),
        home: SettingsScreen(appState: appState),
      ),
    );

    expect(find.byType(SwitchListTile), findsNWidgets(2));
    expect(find.text('Sanitize links'), findsOneWidget);
    expect(find.text('Strip EXIF from uploaded photos'), findsOneWidget);

    expect(appState.settings.sanitizeLinks, isTrue);
    expect(appState.settings.stripExif, isTrue);

    await tester.tap(find.byKey(const Key('setting_sanitize_links')));
    await tester.pumpAndSettle();
    expect(appState.settings.sanitizeLinks, isFalse);

    await tester.tap(find.byKey(const Key('setting_strip_exif')));
    await tester.pumpAndSettle();
    expect(appState.settings.stripExif, isFalse);
  });
}
