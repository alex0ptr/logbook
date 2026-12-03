/// The colors a project or group can start with, as opaque ARGB integers.
const projectPalette = <int>[
  0xFFE4572E, 0xFFF3A712, 0xFFA8C256, 0xFF29A18C, //
  0xFF2E86AB, 0xFF4B6CB7, 0xFF7B5EA7, 0xFFC0568C,
  0xFFD1495B, 0xFF8C6A4F, 0xFF5C7A89, 0xFF6BA368,
];

/// The color of a project stored before projects had colors.
const defaultProjectColor = 0xFF8A8174;

/// Something time can be tracked on, identified by a whitespace-free name.
final class Project {
  const Project({
    required this.id,
    required this.name,
    this.description,
    this.estimate,
    this.archived = false,
    this.color = defaultProjectColor,
  });

  final int id;
  final String name;

  /// What the project is about, on one line; null if there is none.
  final String? description;

  /// The planned time, with second precision; null if there is none.
  final Duration? estimate;

  /// Whether the project is hidden from the project list. An archived
  /// project cannot be started.
  final bool archived;

  /// The project's own color as an opaque ARGB integer.
  final int color;

  /// The part of the name before the first `/`, or null for a project
  /// without one. Projects sharing it are shown together.
  String? get group {
    final slash = name.indexOf('/');
    return slash < 0 ? null : name.substring(0, slash);
  }

  /// The name without its group: the part after the first `/`.
  String get localName {
    final slash = name.indexOf('/');
    return slash < 0 ? name : name.substring(slash + 1);
  }

  /// This project with the given fields replaced. Null keeps a field, so
  /// this cannot remove a description or an estimate.
  Project copyWith({String? name, bool? archived, int? color}) => Project(
    id: id,
    name: name ?? this.name,
    description: description,
    estimate: estimate,
    archived: archived ?? this.archived,
    color: color ?? this.color,
  );

  @override
  bool operator ==(Object other) =>
      other is Project &&
      other.id == id &&
      other.name == name &&
      other.description == description &&
      other.estimate == estimate &&
      other.archived == archived &&
      other.color == color;

  @override
  int get hashCode =>
      Object.hash(id, name, description, estimate, archived, color);

  @override
  String toString() => 'Project($id, $name${archived ? ', archived' : ''})';
}

/// How much of a project's estimate is used up.
final class ProjectUsage {
  const ProjectUsage({required this.used, required this.estimate});

  /// The summed duration of all of the project's time entries, the running
  /// one included, with overlaps counted twice.
  final Duration used;

  /// The planned time; always longer than zero.
  final Duration estimate;

  /// [used] as a whole percent of the [estimate]; above 100 on an overrun.
  int get percent => (used.inSeconds * 100 / estimate.inSeconds).round();

  /// Whether more time is used than planned.
  bool get isOverrun => used > estimate;
}

/// A top-level item of the project list: a group or an ungrouped project.
sealed class ProjectBlock {
  const ProjectBlock();

  /// The identity of the block, stable across restarts: `group:<name>` or
  /// `project:<id>`. It is what [Logbook.moveBlock] takes.
  String get key;
}

/// Projects sharing the part of their name before the first `/`.
final class ProjectGroup extends ProjectBlock {
  const ProjectGroup({
    required this.name,
    required this.color,
    required this.projects,
  });

  final String name;

  /// The group's color as an opaque ARGB integer.
  final int color;

  /// The projects of the group, alphabetically ignoring case.
  final List<Project> projects;

  @override
  String get key => 'group:$name';
}

/// A project whose name has no `/`, shown on its own.
final class UngroupedProject extends ProjectBlock {
  const UngroupedProject(this.project);

  final Project project;

  @override
  String get key => 'project:${project.id}';
}

/// A span of time booked on one project. Starts and ends are whole minutes.
///
/// The running entry is the one without an [end].
final class TimeEntry {
  const TimeEntry({
    required this.id,
    required this.projectId,
    required this.start,
    this.end,
    this.note,
    this.externalIds = const [],
  });

  final int id;
  final int projectId;
  final DateTime start;
  final DateTime? end;

  /// What was done, on one line; null if there is none.
  final String? note;

  /// The IDs under which an agent filed the entry in other systems, in the
  /// order it gave them. Logbook stores and returns them without reading
  /// them; empty if there are none.
  final List<String> externalIds;

  bool get isRunning => end == null;

  /// The length of a completed entry; zero for the running entry.
  Duration get duration => end == null ? Duration.zero : end!.difference(start);

  TimeEntry copyWith({DateTime? start, DateTime? end}) => TimeEntry(
    id: id,
    projectId: projectId,
    start: start ?? this.start,
    end: end ?? this.end,
    note: note,
    externalIds: externalIds,
  );

  /// This entry booked on the project with [projectId] instead.
  TimeEntry withProject(int projectId) => TimeEntry(
    id: id,
    projectId: projectId,
    start: start,
    end: end,
    note: note,
    externalIds: externalIds,
  );

  /// This entry with [note] in place of its own; null removes the note.
  TimeEntry withNote(String? note) => TimeEntry(
    id: id,
    projectId: projectId,
    start: start,
    end: end,
    note: note,
    externalIds: externalIds,
  );

  /// This entry with [externalIds] in place of its own.
  TimeEntry withExternalIds(List<String> externalIds) => TimeEntry(
    id: id,
    projectId: projectId,
    start: start,
    end: end,
    note: note,
    externalIds: externalIds,
  );

  @override
  bool operator ==(Object other) =>
      other is TimeEntry &&
      other.id == id &&
      other.projectId == projectId &&
      other.start.isAtSameMomentAs(start) &&
      (other.end == null
          ? end == null
          : end != null && other.end!.isAtSameMomentAs(end!)) &&
      other.note == note &&
      _sameIds(other.externalIds, externalIds);

  @override
  int get hashCode => Object.hash(
    id,
    projectId,
    start.microsecondsSinceEpoch,
    end?.microsecondsSinceEpoch,
    note,
    Object.hashAll(externalIds),
  );

  static bool _sameIds(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  String toString() => 'TimeEntry($id, project $projectId, $start – $end)';
}

/// What is being tracked right now, as shown in the player.
final class TimerStatus {
  const TimerStatus({
    required this.entry,
    required this.project,
    required this.elapsed,
  });

  final TimeEntry entry;
  final Project project;

  /// Whole minutes since the start, never negative.
  final Duration elapsed;
}

/// A failed operation. The [message] is English and meant for the user.
sealed class LogbookException implements Exception {
  const LogbookException(this.message);

  final String message;

  @override
  String toString() => '$runtimeType: $message';
}

/// The input breaks a rule.
final class ValidationException extends LogbookException {
  const ValidationException(super.message);
}

/// A referenced project or entry does not exist.
final class NotFoundException extends LogbookException {
  const NotFoundException(super.message);
}

/// The operation clashes with the current state, e.g. a duplicate name.
final class ConflictException extends LogbookException {
  const ConflictException(super.message);
}
