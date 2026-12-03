/// The OpenRPC contract "Logbook API".
///
/// This document is the source of truth of the API. The server returns it
/// from `rpc.discover`, validates every call's params against it and
/// derives the MCP tools from it. Version 1 only changes in
/// backwards-compatible ways: new methods, new optional parameters and new
/// result fields, with the minor or patch version raised.
library;

const apiVersion = '1.2.0';

const _id = {r'$ref': '#/components/schemas/Id'};
const _timestamp = {r'$ref': '#/components/schemas/Timestamp'};
const _duration = {r'$ref': '#/components/schemas/Duration'};
const _color = {r'$ref': '#/components/schemas/Color'};
const _project = {r'$ref': '#/components/schemas/Project'};
const _entry = {r'$ref': '#/components/schemas/Entry'};
const _externalIds = {
  'type': 'array',
  'maxItems': 16,
  'uniqueItems': true,
  'items': {'type': 'string', 'minLength': 1, 'maxLength': 128},
};

Map<String, Object?> _param(
  String name,
  String description,
  Map<String, Object?> schema, {
  bool required = false,
}) => {
  'name': name,
  'description': description,
  'required': required,
  'schema': schema,
};

Map<String, Object?> _method(
  String name,
  String summary, {
  String? description,
  List<Map<String, Object?>> params = const [],
  required String resultName,
  required Map<String, Object?> result,
}) => {
  'name': name,
  'summary': summary,
  'description': ?description,
  'paramStructure': 'by-name',
  'params': params,
  'result': {'name': resultName, 'schema': result},
  'errors': [
    {r'$ref': '#/components/errors/Unauthorized'},
    {r'$ref': '#/components/errors/Validation'},
    {r'$ref': '#/components/errors/NotFound'},
    {r'$ref': '#/components/errors/Conflict'},
  ],
};

Map<String, Object?> _nullOr(Map<String, Object?> schema) => {
  'oneOf': [
    {'type': 'null'},
    schema,
  ],
};

/// The OpenRPC document of the API.
final Map<String, Object?> openRpcDocument = {
  'openrpc': '1.3.2',
  'info': {
    'title': 'Logbook API',
    'version': apiVersion,
    'description':
        'Local API of the Logbook time tracker. It listens on 127.0.0.1 '
        'only and every call needs "Authorization: Bearer <token>". Times '
        'go in as local time (2026-11-26T09:42:00), as UTC '
        '(2026-11-26T08:42:00Z) or with an offset (+01:00) and come out as '
        'UTC with Z. Durations are ISO 8601 with hours, minutes and '
        'seconds only (PT1H30M).',
  },
  'servers': [
    {'name': 'local', 'url': 'http://127.0.0.1:{port}/v1/rpc'},
  ],
  'methods': [
    _method(
      'rpc.discover',
      'Returns this OpenRPC document.',
      resultName: 'document',
      result: {'type': 'object'},
    ),
    _method(
      'system.info',
      'Returns the API version and the local time zone.',
      description:
          'Use utcOffset to present the UTC timestamps of the API in the '
          "user's days.",
      resultName: 'info',
      result: {r'$ref': '#/components/schemas/SystemInfo'},
    ),
    _method(
      'projects.list',
      'Lists projects in the order of the project list.',
      description:
          'Groups come in their manual order with their projects '
          'alphabetically, ungrouped projects in between. Archived '
          'projects are left out unless includeArchived is true. To turn '
          'project names into IDs, give names.',
      params: [
        _param(
          'includeArchived',
          'Also list archived projects. Default false. Not together with '
              'names.',
          {'type': 'boolean'},
        ),
        _param(
          'search',
          'Only projects whose name or description contains this text, '
              'ignoring case. Not together with names.',
          {'type': 'string'},
        ),
        _param(
          'names',
          'Only the projects with exactly these names, compared ignoring '
              'case; at most one project per name. Archived projects are '
              'always included. A name without a project is left out, not '
              'an error. The order is that of the project list. Not '
              'together with search or includeArchived.',
          {
            'type': 'array',
            'minItems': 1,
            'maxItems': 100,
            'uniqueItems': true,
            'items': {'type': 'string', 'minLength': 1},
          },
        ),
      ],
      resultName: 'projects',
      result: {'type': 'array', 'items': _project},
    ),
    _method(
      'projects.create',
      'Creates a project.',
      description:
          'The name has no whitespace, does not start or end with "/" and '
          'is unique ignoring case, archived projects included. The part '
          'before the first "/" is the name of its group.',
      params: [
        _param('name', 'The name of the project.', {
          'type': 'string',
        }, required: true),
        _param('description', 'What the project is about, on one line.', {
          'type': 'string',
          'maxLength': 256,
        }),
        _param('estimate', 'The planned time.', _duration),
      ],
      resultName: 'project',
      result: _project,
    ),
    _method(
      'projects.update',
      'Changes the name, description or estimate of a project.',
      description:
          'Only the given fields change; the time entries stay attached. '
          'An empty description removes it and an estimate of PT0S removes '
          'the estimate.',
      params: [
        _param('id', 'The ID of the project.', _id, required: true),
        _param('name', 'The new name.', {'type': 'string'}),
        _param('description', 'The new description; empty removes it.', {
          'type': 'string',
          'maxLength': 256,
        }),
        _param('estimate', 'The new estimate; PT0S removes it.', _duration),
      ],
      resultName: 'project',
      result: _project,
    ),
    _method(
      'projects.archive',
      'Hides a project from the project list.',
      description:
          'Refused with a conflict while the project is running. Archived '
          'projects keep their entries and cannot be started.',
      params: [_param('id', 'The ID of the project.', _id, required: true)],
      resultName: 'project',
      result: _project,
    ),
    _method(
      'projects.restore',
      'Brings an archived project back to the project list.',
      description: 'The project keeps the position of its block.',
      params: [_param('id', 'The ID of the project.', _id, required: true)],
      resultName: 'project',
      result: _project,
    ),
    _method(
      'projects.setColor',
      'Sets the color of a project.',
      params: [
        _param('id', 'The ID of the project.', _id, required: true),
        _param('color', 'The new color.', _color, required: true),
      ],
      resultName: 'project',
      result: _project,
    ),
    _method(
      'projects.reorder',
      'Moves a top-level block of the project list.',
      description:
          'A block is a group or an ungrouped project, named by the block '
          'key that projects.list gives. It moves in front of the block '
          'named by before, or to the end if before is left out. Returns '
          'the project list in its new order.',
      params: [
        _param('block', 'The key of the block to move.', {
          'type': 'string',
        }, required: true),
        _param('before', 'The key of the block to move in front of.', {
          'type': 'string',
        }),
      ],
      resultName: 'projects',
      result: {'type': 'array', 'items': _project},
    ),
    _method(
      'groups.setColor',
      'Sets the color of a group.',
      params: [
        _param('group', 'The name of the group.', {
          'type': 'string',
        }, required: true),
        _param('color', 'The new color.', _color, required: true),
      ],
      resultName: 'group',
      result: {r'$ref': '#/components/schemas/Group'},
    ),
    _method(
      'entries.list',
      'Lists the completed time entries of a time range.',
      description:
          'Lists the entries that start at or after from and before to, '
          'earliest first. An entry belongs to the day of its start, so one '
          'that starts inside the range counts even if it ends outside it. '
          'The running entry is not listed; see timer.status.',
      params: [
        _param(
          'from',
          'The start of the range, included.',
          _timestamp,
          required: true,
        ),
        _param(
          'to',
          'The end of the range, not included.',
          _timestamp,
          required: true,
        ),
        _param('project', 'Only entries of this project.', _id),
      ],
      resultName: 'entries',
      result: {'type': 'array', 'items': _entry},
    ),
    _method(
      'entries.create',
      'Books a completed time entry.',
      description:
          'Give the start and either the end or the duration. Times are '
          'rounded to the nearest minute and the entry lasts at least one '
          'minute. Overlaps and entries over midnight are allowed.',
      params: [
        _param('project', 'The ID of the project.', _id, required: true),
        _param('start', 'When the entry starts.', _timestamp, required: true),
        _param('end', 'When it ends. Not together with duration.', _timestamp),
        _param(
          'duration',
          'How long it lasts. Not together with end.',
          _duration,
        ),
        _param('note', 'A note, on one line.', {
          'type': 'string',
          'maxLength': 256,
        }),
        _param(
          'externalIds',
          'The IDs under which the entry is filed elsewhere, e.g. the URN of '
              'the calendar event it was booked from. Logbook only stores '
              'and returns them.',
          _externalIds,
        ),
      ],
      resultName: 'entry',
      result: _entry,
    ),
    _method(
      'entries.update',
      'Corrects a time entry.',
      description:
          'A new start alone moves the entry and keeps its duration; a new '
          'end alone changes the end; a new duration alone moves the end. '
          'Two of start, end and duration are set as given; all three are '
          'refused. An end at or before the start is refused. An empty note '
          'removes it. The running entry takes no end or duration, and its '
          'new start must not lie in the future. The external IDs are '
          'replaced as a whole, never one by one: leave them out to keep '
          'them, give an empty list to remove them all.',
      params: [
        _param('id', 'The ID of the entry.', _id, required: true),
        _param('start', 'The new start.', _timestamp),
        _param('end', 'The new end.', _timestamp),
        _param('duration', 'The new duration.', _duration),
        _param('note', 'The new note; empty removes it.', {
          'type': 'string',
          'maxLength': 256,
        }),
        _param('project', 'The ID of the project to book it on.', _id),
        _param(
          'externalIds',
          'All external IDs of the entry from now on, replacing the ones it '
              'has; an empty list removes them.',
          _externalIds,
        ),
      ],
      resultName: 'entry',
      result: _entry,
    ),
    _method(
      'entries.delete',
      'Deletes a time entry.',
      description: 'Deleting the running entry discards it.',
      params: [_param('id', 'The ID of the entry.', _id, required: true)],
      resultName: 'nothing',
      result: {'type': 'null'},
    ),
    _method(
      'timer.start',
      'Starts tracking a project now.',
      description:
          'A running entry on another project ends at the same minute. '
          'Starting the running project again changes nothing except that '
          'a given note replaces its note. Archived projects cannot be '
          'started.',
      params: [
        _param('project', 'The ID of the project.', _id, required: true),
        _param('note', 'A note for the new entry, on one line.', {
          'type': 'string',
          'maxLength': 256,
        }),
      ],
      resultName: 'entry',
      result: _entry,
    ),
    _method(
      'timer.stop',
      'Ends the running entry now.',
      description:
          'Returns the completed entry, or null if nothing ran or the '
          'entry was dropped because it lasted less than half a minute.',
      resultName: 'entry',
      result: _nullOr(_entry),
    ),
    _method(
      'timer.status',
      'Returns what is being tracked, or null if nothing is.',
      resultName: 'timer',
      result: _nullOr({r'$ref': '#/components/schemas/Timer'}),
    ),
  ],
  'components': {
    'schemas': {
      'Id': {'type': 'integer', 'minimum': 1},
      'Timestamp': {
        'type': 'string',
        'format': 'date-time',
        'description':
            'ISO 8601. Input: local time without a suffix, UTC with Z or '
            'with an offset. Output: UTC with Z and whole seconds.',
      },
      'Duration': {
        'type': 'string',
        'format': 'duration',
        'description':
            'ISO 8601 duration with hours, minutes and seconds only, '
            'e.g. PT1H30M, PT45M, PT0S.',
      },
      'Color': {
        'type': 'string',
        'format': 'color',
        'description': 'An opaque color as #rrggbb.',
      },
      'SystemInfo': {
        'type': 'object',
        'properties': {
          'apiVersion': {'type': 'string'},
          'utcOffset': {
            'type': 'string',
            'format': 'duration',
            'description':
                'The local offset from UTC, negative with a leading "-".',
          },
          'zone': {
            'type': 'string',
            'description': 'The name of the local time zone.',
          },
        },
        'required': ['apiVersion', 'utcOffset', 'zone'],
        'additionalProperties': false,
      },
      'Project': {
        'type': 'object',
        'properties': {
          'id': _id,
          'name': {'type': 'string'},
          'group': {
            'type': ['string', 'null'],
            'description': 'The part of the name before the first "/".',
          },
          'description': {
            'type': ['string', 'null'],
          },
          'estimate': {
            'type': ['string', 'null'],
            'format': 'duration',
          },
          'used': {
            'type': ['string', 'null'],
            'format': 'duration',
            'description':
                'The summed duration of all entries of the project, the '
                'running one included. Null for a project without an '
                'estimate.',
          },
          'archived': {'type': 'boolean'},
          'color': _color,
          'groupColor': {
            'type': ['string', 'null'],
            'format': 'color',
            'description':
                'The color of the project\'s group; null without a group.',
          },
          'block': {
            'type': 'string',
            'description':
                'The key of the top-level block of the project list the '
                'project belongs to: "group:<name>" or "project:<id>".',
          },
        },
        'required': [
          'id',
          'name',
          'group',
          'description',
          'estimate',
          'used',
          'archived',
          'color',
          'groupColor',
          'block',
        ],
        'additionalProperties': false,
      },
      'Group': {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'color': _color,
        },
        'required': ['name', 'color'],
        'additionalProperties': false,
      },
      'Entry': {
        'type': 'object',
        'properties': {
          'id': _id,
          'project': {
            ..._id,
            'description': 'The ID of the project the entry is booked on.',
          },
          'projectName': {
            'type': 'string',
            'description':
                'The name of the project at the time of the call; after a '
                'rename the same entry gives the new name. project is the '
                'stable reference.',
          },
          'start': _timestamp,
          'end': {
            'type': ['string', 'null'],
            'format': 'date-time',
            'description': 'Null while the entry is running.',
          },
          'duration': {
            'type': ['string', 'null'],
            'format': 'duration',
            'description': 'Null while the entry is running.',
          },
          'note': {
            'type': ['string', 'null'],
          },
          'externalIds': {
            ..._externalIds,
            'description':
                'The IDs under which the entry is filed in other systems, in '
                'the order they were given; empty if there are none.',
          },
        },
        'required': [
          'id',
          'project',
          'projectName',
          'start',
          'end',
          'duration',
          'note',
          'externalIds',
        ],
        'additionalProperties': false,
      },
      'Timer': {
        'type': 'object',
        'properties': {
          'entry': _entry,
          'project': _project,
          'elapsed': {
            ..._duration,
            'description': 'Whole minutes since the start.',
          },
        },
        'required': ['entry', 'project', 'elapsed'],
        'additionalProperties': false,
      },
    },
    'errors': {
      'Unauthorized': {
        'code': -32001,
        'message': 'The bearer token is missing or wrong.',
        'data': 'unauthorized',
      },
      'Validation': {
        'code': -32002,
        'message': 'The input breaks a rule (also -32602 for params).',
        'data': 'validation',
      },
      'NotFound': {
        'code': -32003,
        'message': 'A referenced project or entry does not exist.',
        'data': 'not_found',
      },
      'Conflict': {
        'code': -32004,
        'message': 'The operation clashes with the current state.',
        'data': 'conflict',
      },
    },
  },
};
