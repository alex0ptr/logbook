import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/app.dart';
import 'package:logbook_app/src/connect_claude.dart';
import 'package:logbook_app/src/hotkeys.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const endpoint = McpEndpoint(port: 48213, token: 's3cret-token-42');
  late Logbook logbook;

  setUp(() {
    logbook = Logbook(
      store: InMemoryStore(),
      clock: FakeClock(DateTime(2026, 11, 26, 9)),
    );
  });

  tearDown(() => logbook.dispose());

  Future<void> showApp(WidgetTester tester, {McpEndpoint? mcp}) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(LogbookApp(logbook: logbook, mcp: mcp));
    await tester.pumpAndSettle();
  }

  String shownCommand(WidgetTester tester) =>
      tester.widget<SelectableText>(find.byKey(const Key('mcp-command'))).data!;

  test('the command is the one of the readme, with the token in place', () {
    expect(
      endpoint.command(),
      'claude mcp add --scope user --transport http logbook '
      'http://127.0.0.1:48213/mcp \\\n'
      '  --header "Authorization: Bearer s3cret-token-42"',
    );
  });

  testWidgets('without a running API there is no robot', (tester) async {
    await showApp(tester);

    expect(find.byTooltip('Connect Claude Code'), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the robot shows the command with the token hidden', (
    tester,
  ) async {
    await showApp(tester, mcp: endpoint);

    await tester.tap(find.byTooltip('Connect Claude Code'));
    await tester.pumpAndSettle();

    expect(shownCommand(tester), contains('http://127.0.0.1:48213/mcp'));
    expect(shownCommand(tester), isNot(contains(endpoint.token)));

    await tester.tap(find.text('Show token'));
    await tester.pump();
    expect(shownCommand(tester), endpoint.command());

    await tester.tap(find.text('Hide token'));
    await tester.pump();
    expect(shownCommand(tester), isNot(contains(endpoint.token)));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('copying puts the whole command with the token on the '
      'clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await showApp(tester, mcp: endpoint);
    await tester.tap(find.byTooltip('Connect Claude Code'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Copy command'));
    await tester.pump();

    expect(copied, endpoint.command());
    expect(find.text('Copied'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the app controls sit at the top right, the archived filter '
      'next to the search', (tester) async {
    await showApp(tester, mcp: endpoint);
    final side = tester.getRect(find.byKey(const Key('split-start')));
    final search = tester.getRect(find.byKey(const Key('projects-search')));

    for (final tooltip in [
      'Mute sounds',
      'Switch to dark mode',
      'Switch to light mode',
      'Connect Claude Code',
    ]) {
      final control = find.byTooltip(tooltip);
      if (control.evaluate().isEmpty) continue;
      final rect = tester.getRect(control);
      expect(rect.left, greaterThan(side.right), reason: tooltip);
      expect(rect.top, lessThan(60), reason: tooltip);
    }
    final shortcuts = tester.getRect(find.byType(HotkeyHelp));
    expect(shortcuts.left, greaterThan(side.right));

    final archived = tester.getRect(find.byTooltip('Show archived projects'));
    expect(archived.left, lessThan(side.right));
    expect(archived.center.dy, closeTo(search.center.dy, 4));

    await tester.pumpWidget(const SizedBox());
  });
}
