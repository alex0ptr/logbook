import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/config.dart';
import 'package:logbook_app/src/config_error_app.dart';

void main() {
  testWidgets('names the problem, its line and the file', (tester) async {
    await tester.pumpWidget(
      const ConfigErrorApp(
        error: ConfigException('Unknown key "speed" in [api].', line: 7),
        configPath: '/Users/me/Library/Application Support/logbook/config.toml',
      ),
    );

    expect(find.text("Logbook can't start"), findsOneWidget);
    expect(find.text('Unknown key "speed" in [api].'), findsOneWidget);
    expect(find.text('Line 7'), findsOneWidget);
    expect(
      find.text('/Users/me/Library/Application Support/logbook/config.toml'),
      findsOneWidget,
    );
    expect(find.textContaining('not changed'), findsOneWidget);
  });

  testWidgets('shows a problem without a line as it is', (tester) async {
    await tester.pumpWidget(
      const ConfigErrorApp(
        error: ConfigException(
          'api.token must be set while the API is enabled.',
        ),
        configPath: '/x/config.toml',
      ),
    );

    expect(find.textContaining('api.token must be set'), findsOneWidget);
    expect(find.textContaining('Line'), findsNothing);
  });
}
