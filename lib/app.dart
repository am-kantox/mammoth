import 'package:material_ui/material_ui.dart';

import 'screens/home_shell.dart';
import 'state/app_state.dart';
import 'theme/mammoth_theme.dart';

class MammothApp extends StatelessWidget {
  const MammothApp({super.key, required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mammoth',
      debugShowCheckedModeBanner: false,
      theme: buildMammothTheme(),
      home: HomeShell(appState: appState),
    );
  }
}
