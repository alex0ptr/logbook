import 'package:flutter/services.dart';
import 'package:logbook_core/logbook_core.dart';
import 'package:material_ui/material_ui.dart';

import 'color_picker.dart';
import 'edit_field.dart';
import 'format.dart';
import 'theme.dart';

/// Creates a project; the core's [Logbook.createProject] fits.
typedef CreateProject = Project Function(
  String name, {
  String? description,
  Duration? estimate,
});

/// Changes fields of a project; the core's [Logbook.updateProject] fits.
typedef UpdateProject = Project Function(
  int id, {
  String? name,
  String? description,
  Duration? estimate,
});

/// The project list on the left: a search field, the archived filter, a form
/// to create a project and a row per project with play, in-place editing and
/// archiving.
class ProjectsPanel extends StatefulWidget {
  const ProjectsPanel({
    super.key,
    required this.searchController,
    required this.searchFocus,
    required this.blocks,
    required this.runningProjectId,
    required this.showArchived,
    required this.onSearch,
    required this.creating,
    required this.onCreatingChanged,
    required this.onShowArchived,
    required this.onCreate,
    required this.onUpdate,
    required this.onArchive,
    required this.onRestore,
    required this.onGroupColor,
    required this.onMoveBlock,
    required this.usageOf,
    required this.onStart,
    required this.onStartToNote,
  });

  /// The search field's text and focus, owned by the screen so that ⌘F can
  /// focus the field from anywhere.
  final TextEditingController searchController;
  final FocusNode searchFocus;

  /// The project list as the core arranges it: groups and ungrouped
  /// projects in their order, already filtered by search and archived state.
  final List<ProjectBlock> blocks;
  final int? runningProjectId;
  final bool showArchived;

  /// Called with the text of the search field at every change.
  final void Function(String text) onSearch;
  final void Function(bool show) onShowArchived;

  /// Whether the new project form is open, and a request to open or close
  /// it. The screen owns this, so that ⌘N can open the form.
  final bool creating;
  final void Function(bool open) onCreatingChanged;

  final CreateProject onCreate;
  final UpdateProject onUpdate;
  final void Function(int projectId) onArchive;
  final void Function(int projectId) onRestore;
  final void Function(String group, int color) onGroupColor;

  /// Moves the block with the first key in front of the block with the
  /// second key, or to the end if that is null.
  final void Function(String key, String? before) onMoveBlock;

  /// How much of the estimate of a project is used; null without estimate.
  final ProjectUsage? Function(int projectId) usageOf;
  final void Function(int projectId) onStart;

  /// Starts a project and puts the cursor in the note of the player.
  final void Function(int projectId) onStartToNote;

  @override
  State<ProjectsPanel> createState() => _ProjectsPanelState();
}

class _ProjectsPanelState extends State<ProjectsPanel> {
  int? _editingId;
  final _collapsed = <String>{};

  /// Which of the [_candidates] is marked while searching, counted from the
  /// top. It starts over at the top whenever the search text changes.
  var _selected = 0;

  /// The projects Enter in the search field can start, in the order the list
  /// shows them. Collapsed groups and archived projects are left out,
  /// because they cannot be seen or started.
  List<Project> get _candidates => [
    for (final block in widget.blocks)
      ...switch (block) {
        UngroupedProject(:final project) => [project],
        ProjectGroup(:final name, :final projects) =>
          _collapsed.contains(name) ? const <Project>[] : projects,
      }.where((project) => !project.archived),
  ];

  /// The marked project, or null if there is none to mark.
  Project? get _selectedProject {
    final candidates = _candidates;
    if (candidates.isEmpty) return null;
    return candidates[_selected.clamp(0, candidates.length - 1)];
  }

  bool get _searching => widget.searchController.text.trim().isNotEmpty;

  void _searchChanged(String text) {
    setState(() => _selected = 0);
    widget.onSearch(text);
  }

  /// Moves the mark by [step] matches, and not past the first or the last.
  void _moveSelection(int step) {
    final last = _candidates.length - 1;
    if (last < 0) return;
    setState(() => _selected = (_selected + step).clamp(0, last));
  }

  /// Starts the marked project, then empties the search and leaves the
  /// field, so the next keystrokes are not typed into it. With
  /// [thenWriteNote] the cursor goes to the note of the player instead. An
  /// empty search starts nothing, so a stray Enter does no harm.
  void _startSelected({bool thenWriteNote = false}) {
    final project = _selectedProject;
    if (!_searching || project == null) return;
    if (thenWriteNote) {
      widget.onStartToNote(project.id);
    } else {
      widget.onStart(project.id);
    }
    _leaveSearch();
  }

  void _leaveSearch() {
    widget.searchController.clear();
    setState(() => _selected = 0);
    widget.onSearch('');
    widget.searchFocus.unfocus();
  }

  /// [newIndex] is the position among the other blocks, i.e. with the moved
  /// block already taken out.
  void _reorder(int oldIndex, int newIndex) {
    final blocks = widget.blocks;
    final others = [...blocks]..removeAt(oldIndex);
    widget.onMoveBlock(
      blocks[oldIndex].key,
      newIndex < others.length ? others[newIndex].key : null,
    );
  }

  Widget _row(
    Project project, {
    required bool first,
    required bool inGroup,
    Widget? handle,
  }) => _ProjectRow(
    project: project,
    first: first,
    inGroup: inGroup,
    selected: _searching && project.id == _selectedProject?.id,
    running: project.id == widget.runningProjectId,
    editing: project.id == _editingId,
    usage: widget.usageOf(project.id),
    handle: handle,
    onEdit: () => setState(
      () => _editingId = project.id == _editingId ? null : project.id,
    ),
    onUpdate: widget.onUpdate,
    onArchive: () => widget.onArchive(project.id),
    onRestore: () => widget.onRestore(project.id),
    onStart: () => widget.onStart(project.id),
  );

  Widget _block(int index, ProjectBlock block) {
    final handle = ReorderableDragStartListener(
      key: Key('drag-${block.key}'),
      index: index,
      child: Padding(
        padding: EdgeInsets.all(6),
        child: Icon(
          Icons.drag_indicator_rounded,
          size: 18,
          color: LogbookColors.of(context).muted,
        ),
      ),
    );
    return switch (block) {
      UngroupedProject(:final project) => _row(
        project,
        first: true,
        inGroup: false,
        handle: handle,
      ),
      ProjectGroup() => _groupColumn(block, handle),
    };
  }

  Widget _groupColumn(ProjectGroup group, Widget handle) {
    final collapsed = _collapsed.contains(group.name);
    void toggle() => setState(
      () => collapsed
          ? _collapsed.remove(group.name)
          : _collapsed.add(group.name),
    );
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
          child: Row(
            children: [
              IconButton(
                key: Key('group-color-${group.name}'),
                tooltip: 'Change color of ${group.name}',
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.circle, color: Color(group.color)),
                onPressed: () async {
                  final color = await pickColor(context, current: group.color);
                  if (color != null) widget.onGroupColor(group.name, color);
                },
              ),
              Expanded(
                child: InkWell(
                  onTap: toggle,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          group.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.14,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: LogbookColors.of(context).chip,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 1,
                          ),
                          child: Text(
                            '${group.projects.length}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: LogbookColors.of(context).text,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: collapsed
                    ? 'Expand ${group.name}'
                    : 'Collapse ${group.name}',
                onPressed: toggle,
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  collapsed
                      ? Icons.expand_more_rounded
                      : Icons.expand_less_rounded,
                ),
              ),
              handle,
            ],
          ),
        ),
        if (!collapsed)
          for (final project in group.projects)
            _row(project, first: false, inGroup: true),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: LogbookColors.of(context).side,
    // Tab follows the order of the widgets: search, the switches, the form,
    // then the projects. The default order follows screen positions, which
    // mixes up rows of different heights.
    child: FocusTraversalGroup(
      policy: WidgetOrderTraversalPolicy(),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 110),
        children: [
          Row(
            children: [
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: LogbookColors.of(context).pillShadow,
                  ),
                  child: CallbackShortcuts(
                    // These are keys of the search field only. The arrows would
                    // otherwise move the cursor in the text.
                    bindings: {
                      const SingleActivator(LogicalKeyboardKey.escape):
                          _leaveSearch,
                      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                          _moveSelection(1),
                      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                          _moveSelection(-1),
                      const SingleActivator(
                        LogicalKeyboardKey.enter,
                        shift: true,
                      ): () =>
                          _startSelected(thenWriteNote: true),
                    },
                    child: TextField(
                      key: const Key('projects-search'),
                      controller: widget.searchController,
                      focusNode: widget.searchFocus,
                      onChanged: _searchChanged,
                      onSubmitted: (_) => _startSelected(),
                      decoration: _pill(
                        context,
                        'Search projects (⌘K)',
                        Icons.search_rounded,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: widget.showArchived
                    ? 'Hide archived projects'
                    : 'Show archived projects',
                isSelected: widget.showArchived,
                onPressed: () => widget.onShowArchived(!widget.showArchived),
                icon: const Icon(Icons.inventory_2_outlined),
                selectedIcon: const Icon(Icons.inventory_2_rounded),
                style: IconButton.styleFrom(
                  foregroundColor: widget.showArchived
                      ? LogbookColors.of(context).onInk
                      : LogbookColors.of(context).muted,
                  backgroundColor: widget.showArchived
                      ? LogbookColors.of(context).ink
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => widget.onCreatingChanged(!widget.creating),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(
                'New project',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (widget.creating)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _NewProjectForm(
                onCreate: widget.onCreate,
                onClose: () => widget.onCreatingChanged(false),
              ),
            ),
          if (widget.blocks.isNotEmpty)
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: _reorder,
              children: [
                for (final (index, block) in widget.blocks.indexed)
                  Padding(
                    key: ValueKey(block.key),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      // Clipped, so that a hovered row follows the round
                      // corners.
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: LogbookColors.of(context).card,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: LogbookColors.of(context).line,
                        ),
                        boxShadow: LogbookColors.of(context).cardShadow,
                      ),
                      child: _block(index, block),
                    ),
                  ),
              ],
            ),
        ],
      ),
    ),
  );
}

InputDecoration _pill(
  BuildContext context,
  String hint,
  IconData icon, {
  String? errorText,
}) => InputDecoration(
  hintText: hint,
  errorText: errorText,
  errorMaxLines: 3,
  prefixIcon: Icon(icon),
  filled: true,
  fillColor: LogbookColors.of(context).card,
  isDense: true,
  border: _pillBorder(context),
  enabledBorder: _pillBorder(context),
  focusedBorder: _pillBorder(context, focused: true),
);

OutlineInputBorder _pillBorder(BuildContext context, {bool focused = false}) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(24),
      borderSide: BorderSide(
        color: focused
            ? LogbookColors.of(context).accent
            : LogbookColors.of(context).line,
        width: focused ? 1.5 : 1,
      ),
    );

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    required this.project,
    required this.first,
    required this.inGroup,
    required this.selected,
    required this.running,
    required this.editing,
    required this.usage,
    required this.handle,
    required this.onEdit,
    required this.onUpdate,
    required this.onArchive,
    required this.onRestore,
    required this.onStart,
  });

  final Project project;
  final bool first;

  /// Whether the row sits in a group and so shows the name without it.
  final bool inGroup;

  /// Whether Enter in the search field would start this project; it is
  /// marked while searching, so that this is clear.
  final bool selected;
  final bool running;
  final bool editing;

  /// How much of the project's estimate is used; null without an estimate.
  final ProjectUsage? usage;

  /// The drag handle of an ungrouped project, which is a block on its own.
  final Widget? handle;
  final VoidCallback onEdit;
  final UpdateProject onUpdate;
  final VoidCallback onArchive;
  final VoidCallback onRestore;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final id = project.id;
    final description = project.description;
    final estimate = project.estimate;
    final colors = LogbookColors.of(context);
    return Container(
      key: selected ? Key('selected-match-$id') : null,
      decoration: BoxDecoration(
        color: selected ? colors.background : null,
        border: first ? null : Border(top: BorderSide(color: colors.line)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Column(
        children: [
          Row(
            children: [
              _PlayButton(project: project, running: running, onStart: onStart),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      inGroup ? project.localName : project.name,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: running ? FontWeight.w700 : FontWeight.w500,
                        color: project.archived
                            ? LogbookColors.of(context).muted
                            : null,
                      ),
                    ),
                    if (description != null)
                      Text(
                        description,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: LogbookColors.of(context).muted,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: editing
                    ? 'Done editing ${project.name}'
                    : 'Edit ${project.name}',
                onPressed: onEdit,
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                icon: Icon(editing ? Icons.check_rounded : Icons.edit_rounded),
              ),
              if (project.archived)
                IconButton(
                  tooltip: 'Restore ${project.name}',
                  onPressed: onRestore,
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.unarchive_rounded),
                )
              else
                IconButton(
                  tooltip: 'Archive ${project.name}',
                  // The running project must stay visible.
                  onPressed: running ? null : onArchive,
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.archive_rounded),
                ),
              ?handle,
            ],
          ),
          if (usage case final usage?)
            _UsageBar(project.id, usage, Color(project.color)),
          if (editing)
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 4, 8, 8),
              child: Column(
                children: [
                  _Labeled(
                    'Name',
                    EditField(
                      key: Key('project-name-$id'),
                      value: project.name,
                      onCommit: (text) => onUpdate(id, name: text),
                    ),
                  ),
                  _Labeled(
                    'Description',
                    EditField(
                      key: Key('project-description-$id'),
                      value: description ?? '',
                      hint: 'What is it about?',
                      maxLength: 256,
                      onCommit: (text) => onUpdate(id, description: text),
                    ),
                  ),
                  _Labeled(
                    'Estimate',
                    EditField(
                      key: Key('project-estimate-$id'),
                      value: estimate == null ? '' : formatDuration(estimate),
                      hint: 'h:mm',
                      onCommit: (text) =>
                          onUpdate(id, estimate: parseEstimate(text)),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A bar with the used time of a project against its estimate. An overrun
/// fills the bar and turns it, and its text, red.
class _UsageBar extends StatelessWidget {
  const _UsageBar(this.projectId, this.usage, this.projectColor);

  final int projectId;
  final ProjectUsage usage;

  /// The color of the bar while the estimate holds.
  final Color projectColor;

  @override
  Widget build(BuildContext context) {
    final overrun = usage.isOverrun;
    final color = overrun ? LogbookColors.of(context).bad : projectColor;
    return Padding(
      padding: const EdgeInsets.fromLTRB(46, 2, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              key: Key('usage-bar-$projectId'),
              value: overrun
                  ? 1
                  : usage.used.inSeconds / usage.estimate.inSeconds,
              minHeight: 6,
              color: color,
              backgroundColor: tint(color, 0.16),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${formatDuration(usage.used)} of '
            '${formatDuration(usage.estimate)} · ${usage.percent} %',
            key: overrun ? Key('usage-overrun-$projectId') : null,
            style: TextStyle(
              fontSize: 11,
              color: overrun ? color : LogbookColors.of(context).muted,
            ),
          ),
        ],
      ),
    );
  }
}

/// The play button of a project: a circle tinted with the project's color,
/// which fills with it when hovered and while the project runs, then with a
/// soft ring around it. An archived project cannot be started, so its
/// button is grey.
class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.project,
    required this.running,
    required this.onStart,
  });

  final Project project;
  final bool running;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final colors = LogbookColors.of(context);
    final color = Color(project.color);
    final button = IconButton(
      tooltip: 'Start ${project.name}',
      onPressed: project.archived ? null : onStart,
      iconSize: 18,
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(CircleBorder()),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tint(colors.muted, 0.15);
          }
          return running || states.contains(WidgetState.hovered)
              ? color
              : tint(color, 0.17);
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return colors.muted;
          return running || states.contains(WidgetState.hovered)
              ? Colors.white
              : color;
        }),
      ),
      icon: const Icon(Icons.play_arrow_rounded),
    );
    if (!running) return button;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: tint(color, 0.22), spreadRadius: 4)],
      ),
      child: button,
    );
  }
}

class _Labeled extends StatelessWidget {
  const _Labeled(this.label, this.field);

  final String label;
  final Widget field;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: 80,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: LogbookColors.of(context).muted,
          ),
        ),
      ),
      Expanded(
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: LogbookColors.of(context).line),
            ),
          ),
          child: field,
        ),
      ),
    ],
  );
}

/// The in-place form that creates a project from a name, an optional
/// description and an optional estimate, confirmed with Enter. A rejected
/// input stays in the form with the domain error below its field.
class _NewProjectForm extends StatefulWidget {
  const _NewProjectForm({required this.onCreate, required this.onClose});

  final CreateProject onCreate;
  final VoidCallback onClose;

  @override
  State<_NewProjectForm> createState() => _NewProjectFormState();
}

class _NewProjectFormState extends State<_NewProjectForm> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _estimate = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'new project name');
  String? _nameError;
  String? _estimateError;

  @override
  void initState() {
    super.initState();
    // The cursor goes to the name as soon as the form is there. `autofocus`
    // would not do: the screen's root already has the cursor, and autofocus
    // only takes it where nothing has it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _estimate.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  void _submit() {
    setState(() {
      _nameError = null;
      _estimateError = null;
    });
    final Duration estimate;
    try {
      estimate = parseEstimate(_estimate.text);
    } on FormatException catch (e) {
      setState(() => _estimateError = e.message);
      return;
    }
    try {
      widget.onCreate(
        _name.text,
        description: _description.text,
        estimate: estimate,
      );
      widget.onClose();
    } on LogbookException catch (e) {
      setState(() => _nameError = e.message);
    }
  }

  InputDecoration _field(String label, {String? hint, String? errorText}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        errorText: errorText,
        errorMaxLines: 3,
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: LogbookColors.of(context).background,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 12,
        ),
        border: _fieldBorder(context),
        enabledBorder: _fieldBorder(context),
      );

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: LogbookColors.of(context).card,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: LogbookColors.of(context).line),
      boxShadow: LogbookColors.of(context).cardShadow,
    ),
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('new-project-name'),
            controller: _name,
            focusNode: _nameFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_nameError != null) setState(() => _nameError = null);
            },
            decoration: _field(
              'Name',
              hint: 'e.g. acme/web',
              errorText: _nameError,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('new-project-description'),
            controller: _description,
            maxLength: 256,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: _field('Description', hint: 'Optional'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('new-project-estimate'),
            controller: _estimate,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            onChanged: (_) {
              if (_estimateError != null) {
                setState(() => _estimateError = null);
              }
            },
            decoration: _field(
              'Estimate',
              hint: 'h:mm, optional',
              errorText: _estimateError,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: widget.onClose,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: _submit, child: const Text('Create')),
            ],
          ),
        ],
      ),
    ),
  );
}

OutlineInputBorder _fieldBorder(BuildContext context) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(10),
  borderSide: BorderSide(color: LogbookColors.of(context).line),
);
