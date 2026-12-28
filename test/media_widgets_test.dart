import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:mammoth/theme/mammoth_theme.dart';
import 'package:mammoth/widgets/post_body.dart';

void main() {
  testWidgets(
    'NetworkImageWithPlaceholder shows explicit Loading text while not yet loaded',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildMammothTheme(brightness: Brightness.dark),
          home: const Scaffold(
            body: SizedBox(
              width: 300,
              height: 200,
              child: NetworkImageWithPlaceholder(url: ''),
            ),
          ),
        ),
      );

      expect(find.text('⌛ Loading…'), findsOneWidget);
    },
  );
}
