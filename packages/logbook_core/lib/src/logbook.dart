import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'day_view.dart';
import 'domain.dart';
import 'ports.dart';
import 'time.dart';

/// The application facade: the single interface the UI and the API call.
final class Logbook {
  Logbook({
    required this._store,
    required this._clock,
    Random? random,
    this._log = const NoLog(),
  }) : _random = random ?? Random();

  final LogbookStore _store;
  final Clock _clock;

  /// Where the facade says what it does. It logs IDs, counts and outcomes,
  /// never what the user wrote.
  final LogbookLog _log;

  /// Picks the random colors of new projects and groups.
  final Random _random;
  final _changes = StreamController<void>.broadcast();

  /// Emits after every successful write.
  Stream<void> get changes => _changes.stream;

  /// The projects in creation order. Archived ones are left out unless
  /// [includeArchived], and a [search] text keeps those whose name or
  /// description contains it, ignoring case.
  ///
  /// [names] instead keeps exactly the projects with these names, compared
  /// ignoring case, archived ones included; a name without a project is
  /// left out. It is refused together with [search] or [includeArchived].
  List<Project> listProjects({
    bool? includeArchived,
    String? search,
    List<String>? names,
  }) {
    if (names != null) return _projectsNamed(names, search, includeArchived);
    final needle = search?.trim().toLowerCase() ?? '';
    final archivedToo = includeArchived ?? false;
    return [
      for (final project in _store.listProjects())
        if ((archivedToo || !project.archived) &&
            (needle.isEmpty ||
                project.name.toLowerCase().contains(needle) ||
                (project.description?.toLowerCase().contains(needle) ?? false)))
          project,
    ];
  }

  List<Project> _projectsNamed(
    List<String> names,
    String? search,
    bool? includeArchived,
  ) {
    if (search != null) {
      throw const ValidationException(
        'Search projects by text or by names, not both.',
      );
    }
    if (includeArchived != null) {
      throw const ValidationException(
        'Projects asked for by name always include archived ones; leave out '
        'includeArchived.',
      );
    }
    final keys = {for (final name in names) name.toLowerCase()};
    final found = [
      for (final project in _store.listProjects())
        if (keys.contains(project.name.toLowerCase())) project,
    ];
    _log.debug('projects_looked_up', {
      'names': keys.length,
      'found': found.length,
    });
    return found;
  }

  /// The project with [id], archived or not.
  Project project(int id) => _project(id);

  /// Creates a project. A zero [estimate] means none.
  Project createProject(
    String name, {
    String? description,
    Duration? estimate,
  }) => _guard('create_project', () {
    _validateName(name);
    final validDescription = description == null
        ? null
        : _validDescription(description);
    final validEstimate = estimate == null ? null : _validEstimate(estimate);
    _requireFreeName(name);
    final project = _store.insertProject(
      name,
      description: validDescription,
      estimate: validEstimate,
      color: _randomColor(),
    );
    // The new project may have brought a new group, which needs its block
    // and its color.
    _syncGroups();
    _log.info('project_created', {'project': project.id});
    _changed();
    return project;
  });

  /// Changes the given fields of the project with [id]; its time entries stay
  /// attached. An empty [description] or a zero [estimate] removes it.
  Project updateProject(
    int id, {
    String? name,
    String? description,
    Duration? estimate,
  }) => _guard('update_project', () {
    final project = _project(id);
    if (name != null) {
      _validateName(name);
      _requireFreeName(name, except: id);
    }
    final validDescription = description == null
        ? project.description
        : _validDescription(description);
    final validEstimate = estimate == null
        ? project.estimate
        : _validEstimate(estimate);
    final updated = Project(
      id: id,
      name: name ?? project.name,
      description: validDescription,
      estimate: validEstimate,
      archived: project.archived,
      color: project.color,
    );
    _store.updateProject(updated);
    // A rename can move the project to another group, or out of any.
    _syncGroups();
    final changed = [
      if (updated.name != project.name) 'name',
      if (updated.description != project.description) 'description',
      if (updated.estimate != project.estimate) 'estimate',
    ];
    if (changed.isNotEmpty) {
      _log.info('project_updated', {
        'project': id,
        'changed': changed.join(','),
      });
    }
    _changed();
    return _store.findProject(id)!;
  });

  /// Hides the project with [id] from the project list. It is refused while
  /// the project is running.
  Project archiveProject(int id) => _guard('archive_project', () {
    final project = _project(id);
    if (_store.findRunningEntry()?.projectId == id) {
      throw ConflictException(
        'The project "${project.name}" is running and cannot be archived.',
      );
    }
    return _setArchived(project, true);
  });

  /// Brings the archived project with [id] back to the project list.
  Project restoreProject(int id) =>
      _guard('restore_project', () => _setArchived(_project(id), false));

  /// How much of the estimate of the project with [id] is used, or null if
  /// the project has no estimate. It is derived on every call, never stored,
  /// and counts the running entry in whole minutes.
  ProjectUsage? usage(int id) {
    final project = _project(id);
    final estimate = project.estimate;
    if (estimate == null) return null;
    var used = _store.completedDurationOf(id);
    final running = status();
    // The running entry counts too, in whole minutes, so the bar is right
    // while the user works.
    if (running != null && running.project.id == id) used += running.elapsed;
    _log.debug('usage_computed', {'project': id, 'used_s': used.inSeconds});
    return ProjectUsage(used: used, estimate: estimate);
  }

  /// The project list as top-level blocks in their manual order: groups and
  /// ungrouped projects. Within a group the projects are alphabetical,
  /// ignoring case. Archived projects, a [search] and [names] work as in
  /// [listProjects]; a block without a shown project is left out.
  List<ProjectBlock> projectBlocks({
    bool? includeArchived,
    String? search,
    List<String>? names,
  }) {
    final (:order, :colors) = _syncGroups();
    final shown = listProjects(
      includeArchived: includeArchived,
      search: search,
      names: names,
    );
    final groups = <String, List<Project>>{};
    final blocks = <String, ProjectBlock>{};
    for (final project in shown) {
      final group = project.group;
      if (group == null) {
        final block = UngroupedProject(project);
        blocks[block.key] = block;
      } else {
        groups.putIfAbsent(group, () => []).add(project);
      }
    }
    for (final MapEntry(key: name, value: projects) in groups.entries) {
      projects.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      final block = ProjectGroup(
        name: name,
        color: colors[name]!,
        projects: List.unmodifiable(projects),
      );
      blocks[block.key] = block;
    }
    final shownBlocks = [for (final key in order) ?blocks[key]];
    _log.debug('blocks_built', {
      'blocks': shownBlocks.length,
      'projects': shown.length,
    });
    return shownBlocks;
  }

  /// Moves the top-level block with [key] (see [ProjectBlock.key]) in front
  /// of the block with the key [before], or to the end if there is none.
  void moveBlock(String key, {String? before}) => _guard('move_block', () {
    final order = [..._syncGroups().order];
    final from = order.indexOf(key);
    if (!order.remove(key)) {
      throw NotFoundException('There is no project block "$key".');
    }
    // Without a block to go in front of, it goes to the end.
    var index = order.length;
    if (before != null) {
      index = order.indexOf(before);
      if (index < 0) {
        throw NotFoundException('There is no project block "$before".');
      }
    }
    order.insert(index, key);
    _store.saveBlockOrder(order);
    _log.info('block_moved', {'from': from, 'to': index});
    _changed();
  });

  /// Sets the color of the project with [id] to the opaque ARGB [color].
  Project setProjectColor(int id, int color) => _guard('set_project_color', () {
    final project = _project(id);
    _validColor(color);
    _store.updateProject(project.copyWith(color: color));
    _log.info('project_color_set', {'project': id});
    _changed();
    return _store.findProject(id)!;
  });

  /// Sets the color of the group called [group] to the opaque ARGB [color].
  void setGroupColor(String group, int color) => _guard('set_group_color', () {
    final (:order, colors: _) = _syncGroups();
    if (!order.contains('group:$group')) {
      throw NotFoundException('There is no project group "$group".');
    }
    _validColor(color);
    _store.saveGroupColor(group, color);
    // The group is not named: its name comes from the project names.
    _log.info('group_color_set');
    _changed();
  });

  static bool _sameKeys(List<String> a, List<String> b) =>
      a.length == b.length &&
      !Iterable<int>.generate(a.length).any((i) => a[i] != b[i]);

  static void _validColor(int color) {
    if (color < 0xFF000000 || color > 0xFFFFFFFF) {
      throw const ValidationException(
        'A color must be an opaque ARGB value such as 0xFF2E86AB.',
      );
    }
  }

  int _randomColor() => projectPalette[_random.nextInt(projectPalette.length)];

  /// Brings the stored block order and group colors in line with the
  /// projects: a block that has appeared goes to the end of the order, one
  /// without projects is dropped, and a group without a color gets a random
  /// one. Returns both as they are now.
  ({List<String> order, Map<String, int> colors}) _syncGroups() {
    final keys = <String>{};
    final groups = <String>{};
    for (final project in _store.listProjects()) {
      final group = project.group;
      if (group == null) {
        keys.add('project:${project.id}');
      } else {
        keys.add('group:$group');
        groups.add(group);
      }
    }
    final stored = _store.listBlockOrder();
    final order = [
      for (final key in stored)
        if (keys.contains(key)) key,
      for (final key in keys)
        if (!stored.contains(key)) key,
    ];
    if (!_sameKeys(order, stored)) {
      final added = order.where((key) => !stored.contains(key)).length;
      final removed = stored.where((key) => !keys.contains(key)).length;
      if (added > 0) _log.debug('blocks_added', {'count': added});
      if (removed > 0) _log.debug('blocks_removed', {'count': removed});
      _store.saveBlockOrder(order);
    }
    final colors = {..._store.listGroupColors()};
    for (final group in groups) {
      if (!colors.containsKey(group)) {
        // A group gets its color when it is first needed (see GLOSSARY).
        colors[group] = _randomColor();
        _store.saveGroupColor(group, colors[group]!);
        _log.debug('group_color_assigned');
      }
    }
    return (order: order, colors: colors);
  }

  Project _setArchived(Project project, bool archived) {
    if (project.archived != archived) {
      _store.updateProject(project.copyWith(archived: archived));
      _log.info(archived ? 'project_archived' : 'project_restored', {
        'project': project.id,
      });
      _changed();
    }
    return _store.findProject(project.id)!;
  }

  Project _project(int id) =>
      _store.findProject(id) ??
      (throw NotFoundException('There is no project with ID $id.'));

  /// A project the user can still book time on.
  Project _activeProject(int id) {
    final project = _project(id);
    if (project.archived) {
      throw ConflictException(
        'The project "${project.name}" is archived. Restore it first.',
      );
    }
    return project;
  }

  void _requireFreeName(String name, {int? except}) {
    final key = name.toLowerCase();
    if (_store.listProjects().any(
      (p) => p.id != except && p.name.toLowerCase() == key,
    )) {
      throw ConflictException('A project named "$name" already exists.');
    }
  }

  /// Starts tracking the project with [projectId] now.
  ///
  /// An entry running on another project ends at the same minute. If the
  /// project is already running, its entry goes on and only takes over a
  /// given [note]. A [note] is kept with the new entry, e.g. when an earlier
  /// entry is started again.
  TimeEntry start(int projectId, {String? note}) => _guard('start', () {
    final validNote = note == null ? null : _validNote(note);
    _activeProject(projectId);
    final now = roundToMinute(_clock.now());
    final (entry, changed) = _store.transaction(() {
      final running = _store.findRunningEntry();
      if (running?.projectId == projectId) {
        // Pressing play on what already runs must not create an empty entry.
        final replaced = validNote != null && validNote != running!.note;
        _log.debug('tracking_continued', {
          'entry': running!.id,
          'note_replaced': replaced,
        });
        if (!replaced) return (running, false);
        _store.updateEntry(running.withNote(validNote));
        return (_store.findEntry(running.id)!, true);
      }
      // Another project runs: it ends at the very minute the new one starts,
      // so there is neither a gap nor an overlap.
      if (running != null) _end(running, now, 'other_project_started');
      final started = _store.insertEntry(
        projectId: projectId,
        start: now,
        note: validNote,
      );
      _log.info('tracking_started', {
        'project': projectId,
        'entry': started.id,
      });
      return (started, true);
    });
    if (changed) _changed();
    return entry;
  });

  /// Starts the project of the last completed entry again, with that
  /// entry's note, as pressing play on it does. "Last" is the entry that
  /// starts latest, the one at the bottom of the timeline; the running entry
  /// is not one.
  ///
  /// Throws a [NotFoundException] if there is no completed entry yet and a
  /// [ConflictException] if the project of the last entry is archived.
  TimeEntry resume() {
    final last = _guard('resume', () {
      // The store lists completed entries by start, then by ID.
      final entries = _store.listCompletedEntries();
      if (entries.isEmpty) {
        throw const NotFoundException(
          'There is no earlier entry to start again.',
        );
      }
      return entries.last;
    });
    _log.info('tracking_resumed', {'entry': last.id});
    return start(last.projectId, note: last.note);
  }

  /// Ends the running entry now and returns it as a completed time entry.
  ///
  /// Returns null if nothing runs or the entry was dropped because its
  /// rounded length is zero.
  TimeEntry? stop() {
    final running = _store.findRunningEntry();
    if (running == null) return null;
    final completed = _store.transaction(
      () => _end(running, roundToMinute(_clock.now()), 'stopped'),
    );
    _changed();
    return completed;
  }

  /// All completed time entries, earliest first.
  List<TimeEntry> listEntries() => _store.listCompletedEntries();

  /// The completed entries that start at or after [from] and before [to],
  /// earliest first, optionally only those of the project with [projectId].
  /// The running entry is not included, and an entry that starts inside the
  /// range counts even if it ends outside it.
  List<TimeEntry> entriesBetween({
    required DateTime from,
    required DateTime to,
    int? projectId,
  }) {
    if (projectId != null) _project(projectId);
    if (!to.isAfter(from)) return const [];
    final entries = [
      for (final entry in _store.listCompletedEntriesStarting(
        from: from,
        to: to,
      ))
        if (projectId == null || entry.projectId == projectId) entry,
    ];
    _log.debug('entries_listed', {
      'count': entries.length,
      'one_project': projectId != null,
    });
    return entries;
  }

  /// Books a completed time entry on the project with [projectId], from
  /// [start] to [end] or for [duration]; exactly one of the two is given.
  /// Overlaps and entries over midnight are allowed and show as warnings.
  TimeEntry createEntry(
    int projectId, {
    required DateTime start,
    DateTime? end,
    Duration? duration,
    String? note,
    List<String>? externalIds,
  }) => _guard('create_entry', () {
    if ((end == null) == (duration == null)) {
      throw const ValidationException(
        'Give either an end or a duration, not both and not neither.',
      );
    }
    if (duration != null && duration < const Duration(minutes: 1)) {
      throw const ValidationException(
        'A duration must be at least one minute.',
      );
    }
    final validNote = note == null ? null : _validNote(note);
    final validIds = externalIds == null
        ? null
        : _validExternalIds(externalIds);
    _activeProject(projectId);
    final newStart = roundToMinute(start);
    final newEnd = end != null
        ? roundToMinute(end)
        : newStart.add(_wholeMinutes(duration!));
    if (!newEnd.isAfter(newStart)) {
      throw const ValidationException('The end must be after the start.');
    }
    final entry = _store.insertEntry(
      projectId: projectId,
      start: newStart,
      end: newEnd,
      note: validNote,
      externalIds: validIds ?? const [],
    );
    _log.info('entry_created', {
      'entry': entry.id,
      'project': projectId,
      'duration_s': entry.duration.inSeconds,
      if (validIds != null && validIds.isNotEmpty)
        'external_ids': validIds.join(','),
    });
    _changed();
    return entry;
  });

  /// The timeline from the local day of [from] to the local day of [to],
  /// both included: per day that has entries, its completed entries. The
  /// running entry is not listed but counts for the total of its day.
  ///
  /// An entry belongs to the local day of its start (ADR-0001).
  List<Day> days({required DateTime from, required DateTime to}) {
    final first = _dayOf(from);
    final afterLast = _nextDay(_dayOf(to));
    final projects = {for (final p in _store.listProjects()) p.id: p};
    final groupColors = _syncGroups().colors;
    final entries =
        _store.listCompletedEntriesStarting(from: first, to: afterLast).toList()
          ..sort(_byStartThenEnd);
    final byDay = SplayTreeMap<DateTime, List<DayEntry>>();
    final today = _dayOf(_clock.now());
    if (!today.isBefore(first) && today.isBefore(afterLast)) byDay[today] = [];
    for (final entry in entries) {
      byDay
          .putIfAbsent(_dayOf(entry.start), () => [])
          .add(
            DayEntry(
              entry: entry,
              project: projects[entry.projectId]!,
              groupColor: groupColors[projects[entry.projectId]!.group],
            ),
          );
    }
    final running = status();
    final runningDay = running == null ? null : _dayOf(running.entry.start);
    if (runningDay != null &&
        !runningDay.isBefore(first) &&
        runningDay.isBefore(afterLast)) {
      byDay.putIfAbsent(runningDay, () => []);
    }
    final built = [
      for (final MapEntry(key: date, value: entries) in byDay.entries)
        Day(
          date,
          entries,
          isToday: date == today,
          running: date == runningDay ? running!.elapsed : Duration.zero,
        ),
    ];
    _log.debug('days_built', {'days': built.length, 'entries': entries.length});
    return built;
  }

  /// The timeline of the last [count] local days, today included.
  List<Day> recentDays(int count) {
    final today = _dayOf(_clock.now());
    return days(
      from: DateTime(today.year, today.month, today.day - (count - 1)),
      to: today,
    );
  }

  /// Corrects the completed entry with [id] and returns it, optionally
  /// booking it on another project. The running entry has no end, so it
  /// takes no [end] or [duration], and a new [start] must not lie in the
  /// future.
  ///
  /// A new [start] alone moves the entry and keeps its duration; a new [end]
  /// alone changes the end; a new [duration] alone moves the end.
  TimeEntry updateEntry(
    int id, {
    DateTime? start,
    DateTime? end,
    Duration? duration,
    String? note,
    int? projectId,
    List<String>? externalIds,
  }) => _guard('update_entry', () {
    if (start != null && end != null && duration != null) {
      throw const ValidationException(
        'Give at most two of start, end and duration.',
      );
    }
    if (duration != null && duration < const Duration(minutes: 1)) {
      throw const ValidationException(
        'A duration must be at least one minute.',
      );
    }
    final validIds = externalIds == null
        ? null
        : _validExternalIds(externalIds);
    final found = _store.findEntry(id);
    // An entry stays on its project even if that was archived since.
    if (projectId != null && projectId != found?.projectId) {
      _activeProject(projectId);
    }
    final changed = [
      if (start != null) 'start',
      if (end != null) 'end',
      if (duration != null) 'duration',
      if (note != null) 'note',
      if (projectId != null) 'project',
      if (validIds != null) 'external_ids',
    ].join(',');
    final loggedIds = validIds == null
        ? const <String, Object>{}
        : {'external_ids': validIds.join(',')};
    if (found != null && found.isRunning) {
      // The running entry has no end yet, so of its times only the start can
      // change.
      if (end != null || duration != null) {
        throw const ValidationException(
          'A running entry has no end or duration to change.',
        );
      }
      var edited = found;
      if (start != null) {
        final newStart = roundToMinute(start);
        if (newStart.isAfter(_clock.now())) {
          throw const ValidationException(
            'The start must not be in the future.',
          );
        }
        edited = edited.copyWith(start: newStart);
      }
      if (note != null) edited = edited.withNote(_validNote(note));
      if (projectId != null) edited = edited.withProject(projectId);
      if (validIds != null) edited = edited.withExternalIds(validIds);
      _store.updateEntry(edited);
      _log.info('entry_updated', {
        'entry': id,
        'changed': changed,
        'running': true,
        ...loggedIds,
      });
      _changed();
      return _store.findEntry(id)!;
    }
    final entry = _completedEntry(id);
    final given = duration == null ? null : _wholeMinutes(duration);
    // Which two of start, end and duration decide the times is the heart of
    // an edit, so the log says which rule applied.
    final (newStart, newEnd, rule) = switch ((start, end, given)) {
      (final s?, final e?, _) => (
        roundToMinute(s),
        roundToMinute(e),
        'start_and_end_given',
      ),
      (null, final e?, final d?) => (
        roundToMinute(e).subtract(d),
        roundToMinute(e),
        'end_and_duration_given',
      ),
      (final s?, null, _) => (
        roundToMinute(s),
        roundToMinute(s).add(given ?? entry.duration),
        given == null ? 'start_keeps_duration' : 'start_and_duration_given',
      ),
      (null, final e?, null) => (
        entry.start,
        roundToMinute(e),
        'end_changes_length',
      ),
      (null, null, final d?) => (
        entry.start,
        entry.start.add(d),
        'duration_moves_end',
      ),
      (null, null, null) => (entry.start, entry.end!, 'times_unchanged'),
    };
    if (!newEnd.isAfter(newStart)) {
      throw const ValidationException('The end must be after the start.');
    }
    if (rule != 'times_unchanged') {
      _log.debug('entry_times_applied', {'entry': id, 'rule': rule});
    }
    var updated = entry.copyWith(start: newStart, end: newEnd);
    if (note != null) updated = updated.withNote(_validNote(note));
    if (projectId != null) updated = updated.withProject(projectId);
    if (validIds != null) updated = updated.withExternalIds(validIds);
    _store.updateEntry(updated);
    _log.info('entry_updated', {'entry': id, 'changed': changed, ...loggedIds});
    _changed();
    return _store.findEntry(id)!;
  });

  /// The break right before the running entry, if anything runs and a
  /// break precedes it on its day.
  Break? breakBeforeRunning() {
    final running = _store.findRunningEntry();
    if (running == null) return null;
    return days(
      from: running.start,
      to: running.start,
    ).single.breakBeforeRunning(running);
  }

  /// Closes the break before the entry with [nextEntryId] by extending the
  /// entry that holds the latest end before it up to that entry's start.
  void extendPreviousEntry(int nextEntryId) =>
      _guard('extend_previous_entry', () {
        final toClose = _breakBefore(nextEntryId);
        final previous = _store.findEntry(toClose.previousEntryId)!;
        _store.updateEntry(previous.copyWith(end: toClose.end));
        _log.info('break_closed', {
          'entry': previous.id,
          'neighbor': nextEntryId,
          'by': 'extend_previous',
          'minutes': toClose.length.inMinutes,
        });
        _changed();
      });

  /// Closes the break before the entry with [nextEntryId] by moving that
  /// entry's start back to the latest end before it. Its end stays; the
  /// running entry keeps running.
  void startNextEntryEarlier(int nextEntryId) =>
      _guard('start_next_entry_earlier', () {
        final toClose = _breakBefore(nextEntryId);
        final next = _store.findEntry(nextEntryId)!;
        _store.updateEntry(next.copyWith(start: toClose.start));
        _log.info('break_closed', {
          'entry': nextEntryId,
          'neighbor': toClose.previousEntryId,
          'by': 'start_next_earlier',
          'minutes': toClose.length.inMinutes,
        });
        _changed();
      });

  /// Deletes the time entry with [id]. Deleting the running entry discards
  /// it.
  void deleteEntry(int id) => _guard('delete_entry', () {
    final entry = _store.findEntry(id);
    if (entry == null) {
      throw NotFoundException('There is no time entry with ID $id.');
    }
    _store.deleteEntry(id);
    _log.info('entry_deleted', {'entry': id, 'running': entry.isRunning});
    _changed();
  });

  /// Runs [body] and, if it refuses with a [LogbookException], logs that as a
  /// warning before it passes on. The log gets the operation and the kind of
  /// refusal, never the message, which can name a project.
  T _guard<T>(String operation, T Function() body) {
    try {
      return body();
    } on LogbookException catch (e) {
      _log.warn('refused', {
        'operation': operation,
        'kind': switch (e) {
          ValidationException() => 'validation',
          NotFoundException() => 'not_found',
          ConflictException() => 'conflict',
        },
      });
      rethrow;
    }
  }

  /// The completed entry with [id]; the running entry is not one.
  TimeEntry _completedEntry(int id) {
    final entry = _store.findEntry(id);
    if (entry == null || entry.isRunning) {
      throw NotFoundException('There is no time entry with ID $id.');
    }
    return entry;
  }

  Break _breakBefore(int entryId) {
    final entry = _store.findEntry(entryId);
    if (entry == null) {
      throw NotFoundException('There is no time entry with ID $entryId.');
    }
    // A range of one day holds only that day.
    final day = days(from: entry.start, to: entry.start).single;
    final found = entry.isRunning
        ? day.breakBeforeRunning(entry)
        : day.breakBefore(entryId);
    return found ??
        (throw ConflictException(
          'There is no break before time entry $entryId.',
        ));
  }

  static Duration _wholeMinutes(Duration duration) => Duration(
    microseconds:
        (duration.inMicroseconds + Duration.microsecondsPerMinute ~/ 2) ~/
        Duration.microsecondsPerMinute *
        Duration.microsecondsPerMinute,
  );

  static int _byStartThenEnd(TimeEntry a, TimeEntry b) {
    final byStart = a.start.compareTo(b.start);
    if (byStart != 0) return byStart;
    final byEnd = a.end!.compareTo(b.end!);
    return byEnd != 0 ? byEnd : a.id.compareTo(b.id);
  }

  static DateTime _dayOf(DateTime time) {
    final local = time.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  static DateTime _nextDay(DateTime day) =>
      DateTime(day.year, day.month, day.day + 1);

  /// Ends [running] at [end], or drops it if that leaves no length. [reason]
  /// says why it ends, for the log.
  TimeEntry? _end(TimeEntry running, DateTime end, String reason) {
    if (!end.isAfter(running.start)) {
      _store.deleteEntry(running.id);
      _log.info('entry_dropped', {
        'entry': running.id,
        'reason': 'under_half_a_minute',
      });
      return null;
    }
    final completed = running.copyWith(end: end);
    _store.updateEntry(completed);
    _log.info('tracking_stopped', {
      'entry': running.id,
      'duration_s': completed.duration.inSeconds,
      'reason': reason,
    });
    return completed;
  }

  /// The running entry, or null if nothing runs.
  TimerStatus? status() {
    final entry = _store.findRunningEntry();
    if (entry == null) return null;
    final elapsed = _clock.now().difference(entry.start);
    return TimerStatus(
      entry: entry,
      project: _store.findProject(entry.projectId)!,
      elapsed: elapsed.isNegative
          ? Duration.zero
          : Duration(minutes: elapsed.inMinutes),
    );
  }

  /// How long until the clock reaches the next full minute, so that a
  /// display can tick exactly then.
  Duration untilNextMinute() {
    final micros = _clock.now().microsecondsSinceEpoch;
    const minute = Duration.microsecondsPerMinute;
    return Duration(microseconds: minute - micros % minute);
  }

  Future<void> dispose() => _changes.close();

  void _changed() => _changes.add(null);

  static String? _validNote(String note) {
    final trimmed = note.trim();
    if (trimmed.contains(_lineBreak)) {
      throw const ValidationException('A note must be a single line.');
    }
    if (trimmed.length > _longestNote) {
      throw const ValidationException(
        'A note must not be longer than $_longestNote characters.',
      );
    }
    return trimmed.isEmpty ? null : trimmed;
  }

  /// [externalIds] trimmed, in their order; each ID must be one line of at
  /// most [_longestExternalId] characters, and none may repeat.
  static List<String> _validExternalIds(List<String> externalIds) {
    if (externalIds.length > _mostExternalIds) {
      throw const ValidationException(
        'An entry takes at most $_mostExternalIds external IDs.',
      );
    }
    final seen = <String>{};
    for (final id in externalIds) {
      final trimmed = id.trim();
      if (trimmed.isEmpty) {
        throw const ValidationException('An external ID must not be empty.');
      }
      if (trimmed.contains(_lineBreak)) {
        throw const ValidationException(
          'An external ID must be a single line.',
        );
      }
      if (trimmed.length > _longestExternalId) {
        throw const ValidationException(
          'An external ID must not be longer than $_longestExternalId '
          'characters.',
        );
      }
      if (!seen.add(trimmed)) {
        throw const ValidationException(
          'An external ID must not be given twice.',
        );
      }
    }
    return List.unmodifiable(seen);
  }

  static String? _validDescription(String description) {
    final trimmed = description.trim();
    if (trimmed.contains(_lineBreak)) {
      throw const ValidationException(
        'A project description must be a single line.',
      );
    }
    if (trimmed.length > _longestNote) {
      throw const ValidationException(
        'A project description must not be longer than $_longestNote '
        'characters.',
      );
    }
    return trimmed.isEmpty ? null : trimmed;
  }

  static Duration? _validEstimate(Duration estimate) {
    if (estimate.isNegative) {
      throw const ValidationException('An estimate must not be negative.');
    }
    final whole = Duration(seconds: estimate.inSeconds);
    return whole == Duration.zero ? null : whole;
  }

  static const _longestNote = 256;
  static const _longestExternalId = 128;
  static const _mostExternalIds = 16;
  static final _lineBreak = RegExp(r'[\r\n]');
  static final _whitespace = RegExp(r'\s');

  static void _validateName(String name) {
    if (name.isEmpty) {
      throw const ValidationException('A project name must not be empty.');
    }
    if (_whitespace.hasMatch(name)) {
      throw const ValidationException(
        'A project name must not contain whitespace.',
      );
    }
    if (name.startsWith('/') || name.endsWith('/')) {
      throw const ValidationException(
        'A project name must not start or end with "/".',
      );
    }
  }
}
