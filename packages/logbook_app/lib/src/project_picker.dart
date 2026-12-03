import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Asks which of [projects] to pick, narrowed down by a search text.
///
/// The search keeps the projects whose name contains the text, ignoring
/// case. Enter picks the first of them; the project with [currentId], if
/// any, is marked. Returns null if the dialog is dismissed.
Future<Project?> pickProject(
  BuildContext context, {
  required List<Project> projects,
  int? currentId,
}) => showDialog<Project>(
  context: context,
  builder: (_) => _ProjectPicker(projects: projects, currentId: currentId),
);

class _ProjectPicker extends StatefulWidget {
  const _ProjectPicker({required this.projects, this.currentId});

  final List<Project> projects;
  final int? currentId;

  @override
  State<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends State<_ProjectPicker> {
  var _search = '';

  List<Project> get _matches {
    final needle = _search.trim().toLowerCase();
    return [
      for (final project in widget.projects)
        if (project.name.toLowerCase().contains(needle)) project,
    ];
  }

  void _pickFirst() {
    if (_matches.firstOrNull case final project?) {
      Navigator.of(context).pop(project);
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('project-search'),
                autofocus: true,
                onChanged: (text) => setState(() => _search = text),
                onSubmitted: (_) => _pickFirst(),
                decoration: const InputDecoration(
                  hintText: 'Search projects',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: matches.isEmpty
                    ? Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                          'No project matches.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: LogbookColors.of(context).muted,
                          ),
                        ),
                      )
                    : ListView(
                        shrinkWrap: true,
                        children: [
                          for (final project in matches)
                            ListTile(
                              dense: true,
                              title: Text(project.name),
                              trailing: project.id == widget.currentId
                                  ? const Icon(Icons.check_rounded, size: 18)
                                  : null,
                              onTap: () => Navigator.of(context).pop(project),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
