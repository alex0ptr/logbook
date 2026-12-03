import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// One keyboard shortcut, as the help lists it.
final class Hotkey {
  const Hotkey(this.keys, this.what);

  /// The keys, as they are printed on a Mac keyboard.
  final String keys;

  /// What happens, in a few words.
  final String what;
}

/// Every shortcut of the app, in the order the help shows them. Keep it in
/// step with the bindings in the home screen and the search field; the
/// tests check that each of these does what it says.
const hotkeys = [
  Hotkey('⌘K', 'Search projects (⌘F works too)'),
  Hotkey('↑ ↓', 'Choose a match in the search'),
  Hotkey('↩', 'Start the chosen match'),
  Hotkey('⇧↩', 'Start it and write a note'),
  Hotkey('⎋', 'Clear the search'),
  Hotkey('⌘.', 'Stop, or start the last entry again'),
  Hotkey('⌘N', 'Open the new project form'),
  Hotkey('⌘E', 'Show or hide archived projects'),
  Hotkey('⌘D', 'Switch between light and dark'),
  Hotkey('⌘T', 'Jump to today'),
];

/// A keyboard icon that lists the [hotkeys] while the mouse is over it.
class HotkeyHelp extends StatelessWidget {
  const HotkeyHelp({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    return Semantics(
      label: 'Keyboard shortcuts',
      child: Tooltip(
        richMessage: const WidgetSpan(child: _HotkeyList()),
        waitDuration: const Duration(milliseconds: 250),
        padding: EdgeInsets.zero,
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: colors.line),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(Icons.keyboard_outlined, size: 20, color: colors.muted),
        ),
      ),
    );
  }
}

class _HotkeyList extends StatelessWidget {
  const _HotkeyList();

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          for (final hotkey in hotkeys)
            TableRow(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 3, 16, 3),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.background,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: colors.line),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Text(
                          hotkey.keys,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.text,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text(
                    hotkey.what,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: colors.text,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
