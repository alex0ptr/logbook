import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// A one-line text field that saves its text when it is confirmed with Enter
/// or left, and shows [value] again once the edit has been handled. An edit
/// that fails shows its error and leaves the field as it was.
class EditField extends StatefulWidget {
  const EditField({
    super.key,
    required this.value,
    required this.onCommit,
    this.hint,
    this.focusNode,
    this.autofocus = false,
    this.maxLength,
    this.width,
    this.textAlign = TextAlign.start,
    this.style,
    this.quietErrors = false,
  });

  /// What the field shows when nothing is being edited.
  final String value;

  /// Saves the edited text; throws a [LogbookException] or a
  /// [FormatException] if it is invalid.
  final void Function(String text) onCommit;
  final String? hint;

  /// The focus node of the field, if someone else needs to move the cursor
  /// into it; otherwise the field has its own.
  final FocusNode? focusNode;

  /// Whether the field takes the focus when it first appears.
  final bool autofocus;
  final int? maxLength;
  final double? width;
  final TextAlign textAlign;
  final TextStyle? style;

  /// Whether a refused edit only falls back to [value], without a message.
  final bool quietErrors;

  @override
  State<EditField> createState() => _EditFieldState();
}

class _EditFieldState extends State<EditField> {
  late final _controller = TextEditingController(text: widget.value);
  late final _focus = widget.focusNode ?? FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_commitWhenLeft);
    // Asked for once laid out, so that it wins over the focus a closing
    // dialog hands back.
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

  void _commitWhenLeft() {
    if (!_focus.hasFocus) _commit();
  }

  @override
  void didUpdateWidget(EditField old) {
    super.didUpdateWidget(old);
    // Follow changes from elsewhere unless the user is mid-edit.
    if (_controller.text == old.value) _controller.text = widget.value;
  }

  @override
  void dispose() {
    _focus.removeListener(_commitWhenLeft);
    // A focus node that came from outside belongs to whoever made it.
    if (widget.focusNode == null) _focus.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// The text whose edit has been handled but not yet reset to [value].
  /// Enter commits and then leaves the field, which would commit twice.
  String? _handled;

  void _commit() {
    final text = _controller.text;
    if (text == widget.value || text == _handled) return;
    _handled = text;
    try {
      widget.onCommit(text);
    } on LogbookException catch (e) {
      _showError(e.message);
    } on FormatException catch (e) {
      _showError(e.message);
    }
    // The saved text may differ from the typed one, e.g. when trimmed.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (!mounted) return;
        _handled = null;
        _controller.text = widget.value;
      })
      ..scheduleFrame();
  }

  void _showError(String message) {
    if (widget.quietErrors) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: _controller,
      focusNode: _focus,
      maxLength: widget.maxLength,
      textAlign: widget.textAlign,
      cursorColor: widget.style?.color,
      style: widget.style ?? const TextStyle(fontSize: 13),
      onSubmitted: (_) => _commit(),
      decoration: InputDecoration(
        isDense: true,
        counterText: '',
        hintText: widget.hint,
        hintStyle: TextStyle(
          color: (widget.style?.color ?? LogbookColors.of(context).muted)
              .withValues(alpha: 0.6),
        ),
        border: InputBorder.none,
        contentPadding: const EdgeInsets.symmetric(vertical: 4),
      ),
    );
    return widget.width == null
        ? field
        : SizedBox(width: widget.width, child: field);
  }
}
