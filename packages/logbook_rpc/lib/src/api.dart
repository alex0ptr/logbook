import 'package:logbook_core/logbook_core.dart';

import 'errors.dart';
import 'formats.dart';
import 'openrpc.dart';
import 'schema.dart';

typedef _Params = Map<String, Object?>;
typedef _Handler = Object? Function(_Params params);

/// The methods of the contract, called by name with named params. It
/// translates between JSON and the [Logbook] facade and holds no business
/// logic of its own; both transports call it.
final class Api {
  Api({required this.logbook, required this.clock, this.log = const NoLog()}) {
    _handlers = {
      'rpc.discover': (_) => openRpcDocument,
      'system.info': (_) => _systemInfo(),
      'projects.list': _projectsList,
      'projects.create': _projectsCreate,
      'projects.update': _projectsUpdate,
      'projects.archive': (p) => _projectJson(logbook.archiveProject(_id(p))),
      'projects.restore': (p) => _projectJson(logbook.restoreProject(_id(p))),
      'projects.setColor': _projectsSetColor,
      'projects.reorder': _projectsReorder,
      'groups.setColor': _groupsSetColor,
      'entries.list': _entriesList,
      'entries.create': _entriesCreate,
      'entries.update': _entriesUpdate,
      'entries.delete': _entriesDelete,
      'timer.start': _timerStart,
      'timer.stop': (_) => _entryOrNull(logbook.stop()),
      'timer.status': (_) => _timerStatus(),
    };
  }

  final Logbook logbook;
  final Clock clock;

  /// Where the API says what it does: methods called, params it rejected
  /// and failures inside. Never params or results, which hold what the user
  /// wrote.
  final LogbookLog log;
  late final Map<String, _Handler> _handlers;

  static final _schemas =
      (openRpcDocument['components']! as Map<String, Object?>)['schemas']!
          as Map<String, Object?>;

  static final _contract = {
    for (final method in openRpcDocument['methods']! as List<Object?>)
      (method! as Map<String, Object?>)['name']! as String:
          method as Map<String, Object?>,
  };

  /// The names of the methods that can be called.
  Iterable<String> get methodNames => _handlers.keys;

  /// Calls [method] with [params], a JSON object or null for none, and
  /// returns its JSON result. Throws an [RpcException] if the call fails.
  /// [transport] (`rpc` or `mcp`) is only for the log.
  Object? call(String method, Object? params, {String transport = 'rpc'}) {
    final handler = _handlers[method];
    final contract = _contract[method];
    if (handler == null || contract == null) {
      throw RpcException.methodNotFound(method);
    }
    if (params != null && params is! Map) {
      throw const RpcException.invalidParams(
        'The params must be an object with named values.',
      );
    }
    final named = <String, Object?>{
      ...?(params as Map?)?.cast<String, Object?>(),
    };
    final problems = _paramsSchemas[method]!.problems(named);
    if (problems.isNotEmpty) {
      log.warn('params_rejected', {
        'method': method,
        'problems': problems.length,
      });
      throw RpcException.invalidParams(problems.join('; '));
    }
    log.debug('method_called', {'method': method, 'params': named.length});
    try {
      return handler(named);
    } on RpcException {
      rethrow;
    } on ValidationException catch (e) {
      throw RpcException.validation(e.message);
    } on NotFoundException catch (e) {
      throw RpcException.notFound(e.message);
    } on ConflictException catch (e) {
      throw RpcException.conflict(e.message);
    } on FormatException catch (e) {
      throw RpcException.validation(e.message);
    } on Object catch (error) {
      // Not the caller's doing. The caller only hears that something went
      // wrong; the log gets the type, as the message may hold user text.
      log.error('internal_error', {
        'method': method,
        'error_type': error.runtimeType.toString(),
        'transport': transport,
      });
      throw const RpcException.internal();
    }
  }

  /// The JSON schema of the params object of [contract].
  /// The schema of each method's params, built once.
  static final _paramsSchemas = {
    for (final MapEntry(:key, :value) in _contract.entries)
      key: ContractSchema(_paramsSchema(value), schemas: _schemas),
  };

  static Map<String, Object?> _paramsSchema(Map<String, Object?> contract) {
    final params = (contract['params']! as List<Object?>)
        .cast<Map<String, Object?>>();
    return {
      'type': 'object',
      'properties': {for (final p in params) p['name']! as String: p['schema']},
      'required': [
        for (final p in params)
          if (p['required'] == true) p['name'],
      ],
      'additionalProperties': false,
    };
  }

  Object? _systemInfo() {
    final now = clock.now();
    return {
      'apiVersion': apiVersion,
      'utcOffset': formatDuration(now.timeZoneOffset),
      'zone': now.timeZoneName,
    };
  }

  static int _id(_Params params) => params['id']! as int;

  static DateTime? _time(Object? text) =>
      text == null ? null : parseTimestamp(text as String);

  static Duration? _span(Object? text) =>
      text == null ? null : parseDuration(text as String);

  Object? _projectsList(_Params params) {
    final blocks = logbook.projectBlocks(
      includeArchived: params['includeArchived'] as bool?,
      search: params['search'] as String?,
      names: _strings(params['names']),
    );
    final colors = _groupColors();
    return [
      for (final block in blocks)
        for (final project in switch (block) {
          ProjectGroup(:final projects) => projects,
          UngroupedProject(:final project) => [project],
        })
          _projectJson(project, colors),
    ];
  }

  Object? _projectsCreate(_Params params) => _projectJson(
    logbook.createProject(
      params['name']! as String,
      description: params['description'] as String?,
      estimate: _span(params['estimate']),
    ),
  );

  Object? _projectsUpdate(_Params params) => _projectJson(
    logbook.updateProject(
      _id(params),
      name: params['name'] as String?,
      description: params['description'] as String?,
      estimate: _span(params['estimate']),
    ),
  );

  Object? _projectsSetColor(_Params params) => _projectJson(
    logbook.setProjectColor(
      _id(params),
      parseColor(params['color']! as String),
    ),
  );

  Object? _projectsReorder(_Params params) {
    logbook.moveBlock(
      params['block']! as String,
      before: params['before'] as String?,
    );
    return _projectsList(const {});
  }

  Object? _groupsSetColor(_Params params) {
    final name = params['group']! as String;
    logbook.setGroupColor(name, parseColor(params['color']! as String));
    return {'name': name, 'color': formatColor(_groupColors()[name]!)};
  }

  Object? _entriesList(_Params params) {
    final entries = logbook.entriesBetween(
      from: _time(params['from'])!,
      to: _time(params['to'])!,
      projectId: params['project'] as int?,
    );
    // One lookup for the whole list, not one per entry.
    final names = {
      for (final project in logbook.listProjects(includeArchived: true))
        project.id: project.name,
    };
    return [
      for (final entry in entries) _entryJson(entry, names[entry.projectId]!),
    ];
  }

  Object? _entriesCreate(_Params params) => _bookedEntryJson(
    logbook.createEntry(
      params['project']! as int,
      start: _time(params['start'])!,
      end: _time(params['end']),
      duration: _span(params['duration']),
      note: params['note'] as String?,
      externalIds: _strings(params['externalIds']),
    ),
  );

  Object? _entriesUpdate(_Params params) => _bookedEntryJson(
    logbook.updateEntry(
      _id(params),
      start: _time(params['start']),
      end: _time(params['end']),
      duration: _span(params['duration']),
      note: params['note'] as String?,
      projectId: params['project'] as int?,
      externalIds: _strings(params['externalIds']),
    ),
  );

  Object? _entriesDelete(_Params params) {
    logbook.deleteEntry(_id(params));
    return null;
  }

  /// The color of each group by its name, shown or not.
  Map<String, int> _groupColors() => {
    for (final block in logbook.projectBlocks(includeArchived: true))
      if (block is ProjectGroup) block.name: block.color,
  };

  Object? _timerStart(_Params params) => _bookedEntryJson(
    logbook.start(params['project']! as int, note: params['note'] as String?),
  );

  Object? _timerStatus() {
    final status = logbook.status();
    if (status == null) return null;
    return {
      'entry': _entryJson(status.entry, status.project.name),
      'project': _projectJson(status.project),
      'elapsed': formatDuration(status.elapsed),
    };
  }

  Map<String, Object?> _projectJson(
    Project project, [
    Map<String, int>? colors,
  ]) {
    final estimate = project.estimate;
    final groupColor = project.group == null
        ? null
        : (colors ?? _groupColors())[project.group];
    return {
      'id': project.id,
      'name': project.name,
      'group': project.group,
      'description': project.description,
      'estimate': estimate == null ? null : formatDuration(estimate),
      'used': switch (logbook.usage(project.id)) {
        final usage? => formatDuration(usage.used),
        null => null,
      },
      'archived': project.archived,
      'color': formatColor(project.color),
      'groupColor': groupColor == null ? null : formatColor(groupColor),
      'block': project.group == null
          ? 'project:${project.id}'
          : 'group:${project.group}',
    };
  }

  static Map<String, Object?> _entryJson(TimeEntry entry, String projectName) {
    final end = entry.end;
    return {
      'id': entry.id,
      'project': entry.projectId,
      'projectName': projectName,
      'start': formatTimestamp(entry.start),
      'end': end == null ? null : formatTimestamp(end),
      'duration': end == null ? null : formatDuration(entry.duration),
      'note': entry.note,
      'externalIds': entry.externalIds,
    };
  }

  /// The strings of a JSON array, or null if the param was left out.
  static List<String>? _strings(Object? value) =>
      (value as List<Object?>?)?.cast<String>();

  /// The JSON of [entry] with the current name of its project.
  Map<String, Object?> _bookedEntryJson(TimeEntry entry) =>
      _entryJson(entry, logbook.project(entry.projectId).name);

  Object? _entryOrNull(TimeEntry? entry) =>
      entry == null ? null : _bookedEntryJson(entry);
}
