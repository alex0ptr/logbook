import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

/// Asks for one of the colors of the [projectPalette], marking [current].
/// Returns the color as an opaque ARGB integer, or null if the dialog is
/// dismissed.
Future<int?> pickColor(BuildContext context, {required int current}) =>
    showDialog<int>(
      context: context,
      builder: (context) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final color in projectPalette)
                InkResponse(
                  key: Key('swatch-$color'),
                  onTap: () => Navigator.of(context).pop(color),
                  child: CircleAvatar(
                    radius: 16,
                    backgroundColor: Color(color),
                    child: color == current
                        ? const Icon(
                            Icons.check_rounded,
                            size: 18,
                            color: Colors.white,
                          )
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
