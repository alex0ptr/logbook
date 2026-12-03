import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Two panes side by side with a draggable divider.
///
/// The start pane is [initialWidth] wide, at least [minWidth] and at most
/// [maxFraction] of the available width. Dragging the divider resizes it, a
/// double click resets it and, once the divider has focus, the arrow keys
/// move it by [keyStep].
class SplitView extends StatefulWidget {
  const SplitView({
    super.key,
    required this.start,
    required this.end,
    this.initialWidth = 320,
    this.minWidth = 240,
    this.maxFraction = 0.6,
    this.keyStep = 16,
  });

  final Widget start;
  final Widget end;
  final double initialWidth;
  final double minWidth;
  final double maxFraction;
  final double keyStep;

  @override
  State<SplitView> createState() => _SplitViewState();
}

class _SplitViewState extends State<SplitView> {
  late double _width = widget.initialWidth;

  /// The widest the start pane can be at the last layout.
  late double _max = widget.initialWidth;
  final _focus = FocusNode(debugLabel: 'split divider');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _resize(double width) =>
      setState(() => _width = width.clamp(widget.minWidth, _max));

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowLeft) {
      _resize(_width - widget.keyStep);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      _resize(_width + widget.keyStep);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _max = (constraints.maxWidth * widget.maxFraction).clamp(
          widget.minWidth,
          double.infinity,
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              key: const Key('split-start'),
              width: _width.clamp(widget.minWidth, _max),
              child: widget.start,
            ),
            Semantics(
              label: 'Resize the project list',
              child: Focus(
                focusNode: _focus,
                onKeyEvent: _onKey,
                child: MouseRegion(
                  cursor: SystemMouseCursors.resizeColumn,
                  child: GestureDetector(
                    key: const Key('split-divider'),
                    behavior: HitTestBehavior.opaque,
                    // The width follows the pointer from the first touch,
                    // not from where the drag slop ends.
                    dragStartBehavior: DragStartBehavior.down,
                    onTapDown: (_) => _focus.requestFocus(),
                    onHorizontalDragStart: (_) => _focus.requestFocus(),
                    onHorizontalDragUpdate: (details) =>
                        _resize(_width + details.delta.dx),
                    onDoubleTap: () => _resize(widget.initialWidth),
                    child: ListenableBuilder(
                      listenable: _focus,
                      builder: (context, _) => SizedBox(
                        width: 9,
                        child: Center(
                          child: ColoredBox(
                            color: _focus.hasFocus ? colors.ink : colors.line,
                            child: const SizedBox(width: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: widget.end),
          ],
        );
      },
    );
  }
}
