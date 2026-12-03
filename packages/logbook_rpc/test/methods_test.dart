import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_rpc/logbook_rpc.dart';
import 'package:logbook_rpc/src/api.dart';
import 'package:test/test.dart';

/// The edge of the API: JSON in and out, formats and error categories. The
/// business rules themselves are tested through the core facade.
void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Api api;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    api = Api(logbook: logbook, clock: clock);
  });

  tearDown(() => logbook.dispose());

  Map<String, Object?> obj(String method, [Map<String, Object?>? params]) =>
      api.call(method, params ?? {}) as Map<String, Object?>;
  List<Map<String, Object?>> list(
    String method, [
    Map<String, Object?>? params,
  ]) => (api.call(method, params ?? {}) as List).cast<Map<String, Object?>>();

  Matcher failsWith(String kind, {int? code}) => throwsA(
    isA<RpcException>()
        .having((e) => e.kind, 'kind', kind)
        .having((e) => e.code, 'code', code ?? anything),
  );

  /// The UTC text of a local time, as the API prints it.
  String utc(int hour, [int minute = 0, int day = 26]) =>
      formatTimestamp(DateTime(2026, 11, day, hour, minute));

  group('projects', () {
    test('projects.create makes a project with all its details', () {
      final project = obj('projects.create', {
        'name': 'acme/web',
        'description': '  Relaunch ',
        'estimate': 'PT40H30M',
      });

      expect(project['name'], 'acme/web');
      expect(project['group'], 'acme');
      expect(project['description'], 'Relaunch');
      expect(project['estimate'], 'PT40H30M');
      expect(project['archived'], false);
      expect(project['groupColor'], matches(RegExp(r'^#[0-9a-f]{6}$')));
      expect(list('projects.list'), [project]);
    });

    test('projects.create on its own needs only a name', () {
      final project = obj('projects.create', {'name': 'solo'});

      expect(project['description'], isNull);
      expect(project['estimate'], isNull);
      expect(project['groupColor'], isNull);
    });

    test('a bad name is a validation error, a taken name a conflict', () {
      expect(
        () => api.call('projects.create', {'name': 'acme web'}),
        failsWith('validation', code: -32002),
      );
      obj('projects.create', {'name': 'web'});
      expect(
        () => api.call('projects.create', {'name': 'WEB'}),
        failsWith('conflict', code: -32004),
      );
    });

    test('an estimate is normalized and may have seconds', () {
      expect(
        obj('projects.create', {'name': 'a', 'estimate': 'PT90M'})['estimate'],
        'PT1H30M',
      );
      expect(
        obj('projects.create', {
          'name': 'b',
          'estimate': 'PT1M30S',
        })['estimate'],
        'PT1M30S',
      );
    });

    test('projects.update changes only the given fields', () {
      final web = obj('projects.create', {
        'name': 'web',
        'description': 'Shop',
        'estimate': 'PT8H',
      });

      final renamed = obj('projects.update', {
        'id': web['id'],
        'name': 'acme/web',
      });

      expect(renamed['name'], 'acme/web');
      expect(renamed['description'], 'Shop');
      expect(renamed['estimate'], 'PT8H');
    });

    test('an empty description and a zero estimate remove them', () {
      final web = obj('projects.create', {
        'name': 'web',
        'description': 'Shop',
        'estimate': 'PT8H',
      });

      final cleared = obj('projects.update', {
        'id': web['id'],
        'description': '',
        'estimate': 'PT0S',
      });

      expect(cleared['description'], isNull);
      expect(cleared['estimate'], isNull);
      expect(cleared['used'], isNull);
    });

    test('projects.update keeps its entries when renaming', () {
      final web = obj('projects.create', {'name': 'web'});
      obj('entries.create', {
        'project': web['id'],
        'start': '2026-11-26T09:00:00',
        'duration': 'PT1H',
      });

      obj('projects.update', {'id': web['id'], 'name': 'acme/web'});

      expect(
        list('entries.list', {
          'from': '2026-11-26T00:00:00',
          'to': '2026-11-27T00:00:00',
          'project': web['id'],
        }),
        hasLength(1),
      );
    });

    test('projects.update fails for an unknown project or a taken name', () {
      expect(
        () => api.call('projects.update', {'id': 99, 'name': 'x'}),
        failsWith('not_found', code: -32003),
      );
      obj('projects.create', {'name': 'web'});
      final api2 = obj('projects.create', {'name': 'api'});
      expect(
        () => api.call('projects.update', {'id': api2['id'], 'name': 'Web'}),
        failsWith('conflict'),
      );
    });

    test('used time follows the entries and the running one', () {
      final web = obj('projects.create', {'name': 'web', 'estimate': 'PT10H'});
      obj('entries.create', {
        'project': web['id'],
        'start': '2026-11-26T08:00:00',
        'duration': 'PT1H30M',
      });
      clock.set(DateTime(2026, 11, 26, 12));
      obj('timer.start', {'project': web['id']});
      clock.advance(const Duration(minutes: 20));

      expect(list('projects.list').single['used'], 'PT1H50M');
    });

    test('archive and restore, and archive is refused while running', () {
      final web = obj('projects.create', {'name': 'web'});
      final api2 = obj('projects.create', {'name': 'api'});
      obj('timer.start', {'project': web['id']});

      expect(
        () => api.call('projects.archive', {'id': web['id']}),
        failsWith('conflict'),
      );

      expect(obj('projects.archive', {'id': api2['id']})['archived'], true);
      expect(list('projects.list'), hasLength(1));
      expect(list('projects.list', {'includeArchived': true}), hasLength(2));
      expect(obj('projects.restore', {'id': api2['id']})['archived'], false);
      expect(list('projects.list'), hasLength(2));
    });

    test('an archived project cannot be started', () {
      final web = obj('projects.create', {'name': 'web'});
      obj('projects.archive', {'id': web['id']});

      expect(
        () => api.call('timer.start', {'project': web['id']}),
        failsWith('conflict'),
      );
    });

    test('projects.setColor sets the color of the project', () {
      final web = obj('projects.create', {'name': 'web'});

      expect(
        obj('projects.setColor', {
          'id': web['id'],
          'color': '#112233',
        })['color'],
        '#112233',
      );
      expect(
        obj('projects.setColor', {
          'id': web['id'],
          'color': '#ABCDEF',
        })['color'],
        '#abcdef',
      );
    });

    test('a color must be #rrggbb', () {
      final web = obj('projects.create', {'name': 'web'});

      for (final color in ['red', '112233', '#12345']) {
        expect(
          () =>
              api.call('projects.setColor', {'id': web['id'], 'color': color}),
          failsWith('validation', code: -32602),
          reason: color,
        );
      }
    });

    test(
      'groups.setColor sets the color of a group, shown on its projects',
      () {
        obj('projects.create', {'name': 'acme/web'});
        obj('projects.create', {'name': 'acme/api'});

        final group = obj('groups.setColor', {
          'group': 'acme',
          'color': '#445566',
        });

        expect(group, {'name': 'acme', 'color': '#445566'});
        expect(list('projects.list').map((p) => p['groupColor']).toSet(), {
          '#445566',
        });
        expect(
          () => api.call('groups.setColor', {
            'group': 'nope',
            'color': '#445566',
          }),
          failsWith('not_found'),
        );
      },
    );

    test('projects.reorder moves a block before another or to the end', () {
      obj('projects.create', {'name': 'acme/web'});
      obj('projects.create', {'name': 'solo'});
      obj('projects.create', {'name': 'zeta/site'});
      List<Object?> names() => [
        for (final p in list('projects.list')) p['name'],
      ];
      expect(names(), ['acme/web', 'solo', 'zeta/site']);

      final moved = list('projects.reorder', {
        'block': 'group:zeta',
        'before': 'group:acme',
      });
      expect(
        [for (final p in moved) p['name']],
        ['zeta/site', 'acme/web', 'solo'],
      );

      list('projects.reorder', {'block': 'group:zeta'});
      expect(names(), ['acme/web', 'solo', 'zeta/site']);
    });

    test('projects.reorder fails for an unknown block', () {
      obj('projects.create', {'name': 'acme/web'});

      expect(
        () => api.call('projects.reorder', {'block': 'group:nope'}),
        failsWith('not_found'),
      );
      expect(
        () => api.call('projects.reorder', {
          'block': 'group:acme',
          'before': 'group:nope',
        }),
        failsWith('not_found'),
      );
    });
  });

  group('projects.list by names', () {
    setUp(() {
      obj('projects.create', {'name': 'FS-STEP/REA-1272'});
      obj('projects.create', {'name': 'FS-STEP/REA-12720'});
      obj('projects.create', {
        'name': 'notes',
        'description': 'about fs-step/rea-1272',
      });
      final old = obj('projects.create', {'name': 'old'});
      obj('projects.archive', {'id': old['id']});
    });

    List<Object?> named(List<String> names) => [
      for (final p in list('projects.list', {'names': names})) p['name'],
    ];

    test('finds exactly the named project, ignoring case', () {
      expect(named(['fs-step/rea-1272']), ['FS-STEP/REA-1272']);
    });

    test('finds archived projects without includeArchived', () {
      expect(named(['OLD']), ['old']);
    });

    test('leaves out unknown names without an error', () {
      expect(named(['old', 'nope']), ['old']);
      expect(named(['nope']), isEmpty);
    });

    test('keeps the order of the project list', () {
      final everything = [
        for (final p in list('projects.list', {'includeArchived': true}))
          if (p['name'] != 'notes') p['name'],
      ];

      expect(
        named(['old', 'fs-step/rea-12720', 'fs-step/rea-1272']),
        everything,
      );
    });

    test('is refused together with search or includeArchived', () {
      for (final params in <Map<String, Object?>>[
        {
          'names': ['old'],
          'search': 'old',
        },
        {
          'names': ['old'],
          'includeArchived': true,
        },
        {
          'names': ['old'],
          'includeArchived': false,
        },
      ]) {
        expect(
          () => api.call('projects.list', params),
          failsWith('validation', code: -32002),
          reason: '$params',
        );
      }
    });

    test('refuses an empty, repeated or empty-named list', () {
      for (final names in <List<String>>[
        [],
        ['old', 'old'],
        [''],
        [for (var i = 0; i < 101; i++) 'p$i'],
      ]) {
        expect(
          () => api.call('projects.list', {'names': names}),
          failsWith('validation', code: -32602),
          reason: '$names',
        );
      }
    });
  });

  group('entries', () {
    late int web;
    late int docs;

    setUp(() {
      web = obj('projects.create', {'name': 'acme/web'})['id']! as int;
      docs = obj('projects.create', {'name': 'acme/docs'})['id']! as int;
    });

    Map<String, Object?> create(
      String start, {
      String? end,
      String? duration,
      int? project,
      String? note,
      List<String>? externalIds,
    }) => obj('entries.create', {
      'project': project ?? web,
      'start': start,
      'end': ?end,
      'duration': ?duration,
      'note': ?note,
      'externalIds': ?externalIds,
    });

    test('entries.create books an entry and prints it in UTC', () {
      final entry = create(
        '2026-11-26T09:00:00',
        end: '2026-11-26T10:30:00',
        note: 'fix login',
      );

      expect(entry['project'], web);
      expect(entry['projectName'], 'acme/web');
      expect(entry['start'], utc(9));
      expect(entry['end'], utc(10, 30));
      expect(entry['duration'], 'PT1H30M');
      expect(entry['note'], 'fix login');
    });

    group('projectName', () {
      test('every method that returns an entry names its project', () {
        final booked = create('2026-11-26T09:00:00', duration: 'PT1H');
        expect(booked['projectName'], 'acme/web');
        expect(
          obj('entries.update', {
            'id': booked['id'],
            'project': docs,
          })['projectName'],
          'acme/docs',
        );
        expect(
          list('entries.list', {
            'from': '2026-11-26T00:00:00',
            'to': '2026-11-27T00:00:00',
          }).single['projectName'],
          'acme/docs',
        );

        clock.set(DateTime(2026, 11, 26, 12));
        expect(obj('timer.start', {'project': web})['projectName'], 'acme/web');
        final status = obj('timer.status', {});
        expect((status['entry']! as Map)['projectName'], 'acme/web');
        clock.advance(const Duration(minutes: 5));
        expect(obj('timer.stop', {})['projectName'], 'acme/web');
      });

      test('follows a rename of the project', () {
        create('2026-11-26T09:00:00', duration: 'PT1H');
        obj('projects.update', {'id': web, 'name': 'acme/site'});

        final entry = list('entries.list', {
          'from': '2026-11-26T00:00:00',
          'to': '2026-11-27T00:00:00',
        }).single;

        expect(entry['project'], web);
        expect(entry['projectName'], 'acme/site');
      });

      test('is given for entries of archived projects', () {
        create('2026-11-26T09:00:00', duration: 'PT1H', project: docs);
        obj('projects.archive', {'id': docs});

        expect(
          list('entries.list', {
            'from': '2026-11-26T00:00:00',
            'to': '2026-11-27T00:00:00',
          }).single['projectName'],
          'acme/docs',
        );
      });
    });

    group('external IDs', () {
      test('every entry has the list, empty unless it was given IDs', () {
        final plain = create('2026-11-26T09:00:00', duration: 'PT1H');
        final tagged = create(
          '2026-11-26T10:00:00',
          duration: 'PT1H',
          externalIds: ['urn:cal:event/42', 'urn:cal:event/7'],
        );

        expect(plain['externalIds'], isEmpty);
        expect(tagged['externalIds'], ['urn:cal:event/42', 'urn:cal:event/7']);
        final listed =
            api.call('entries.list', {
                  'from': '2026-11-26T00:00:00',
                  'to': '2026-11-27T00:00:00',
                })!
                as List<Object?>;
        expect(
          [for (final e in listed) (e! as Map)['externalIds']],
          [
            isEmpty,
            ['urn:cal:event/42', 'urn:cal:event/7'],
          ],
        );
      });

      test('entries.update replaces them as a whole, keeps or clears them', () {
        final id = create(
          '2026-11-26T09:00:00',
          duration: 'PT1H',
          externalIds: ['a', 'b'],
        )['id'];

        expect(
          obj('entries.update', {
            'id': id,
            'externalIds': ['c'],
          })['externalIds'],
          ['c'],
        );
        expect(obj('entries.update', {'id': id, 'note': 'x'})['externalIds'], [
          'c',
        ]);
        expect(
          obj('entries.update', {
            'id': id,
            'externalIds': <String>[],
          })['externalIds'],
          isEmpty,
        );
      });

      test('the running entry takes them, and timer.status shows them', () {
        clock.set(DateTime(2026, 11, 26, 12));
        final running = obj('timer.start', {'project': web});
        expect(running['externalIds'], isEmpty);

        obj('entries.update', {
          'id': running['id'],
          'externalIds': ['a'],
        });

        final status = obj('timer.status', {});
        expect((status['entry']! as Map)['externalIds'], ['a']);
      });

      test('an ID that breaks a rule is refused', () {
        final id = create('2026-11-26T09:00:00', duration: 'PT1H')['id'];
        final refused = <List<String>>[
          ['x' * 129],
          ['a', 'a'],
          [for (var i = 0; i < 17; i++) 'id-$i'],
          [''],
          ['a\nb'],
        ];

        for (final ids in refused) {
          expect(
            () => api.call('entries.update', {'id': id, 'externalIds': ids}),
            throwsA(
              isA<RpcException>().having(
                (e) => e.code,
                'code',
                anyOf(-32602, -32002),
              ),
            ),
            reason: '$ids',
          );
        }
      });

      test('something that is not a list of strings is refused', () {
        final id = create('2026-11-26T09:00:00', duration: 'PT1H')['id'];

        for (final bad in <Object?>[
          'a',
          7,
          [1],
          null,
        ]) {
          expect(
            () => api.call('entries.update', {'id': id, 'externalIds': bad}),
            throwsA(isA<RpcException>()),
            reason: '$bad',
          );
        }
      });
    });

    test('entries.create takes a duration instead of an end', () {
      final entry = create('2026-11-26T09:00:00', duration: 'PT45M');

      expect(entry['end'], utc(9, 45));
      expect(entry['duration'], 'PT45M');
    });

    test('times go in as local time, UTC or with an offset', () {
      final local = create('2026-11-26T09:00:00', duration: 'PT1H');
      final inUtc = create(utc(9), duration: 'PT1H');
      final offset = DateTime(2026, 11, 26, 9).timeZoneOffset;
      final sign = offset.isNegative ? '-' : '+';
      final abs = offset.abs();
      final text =
          '$sign${abs.inHours.toString().padLeft(2, '0')}:'
          '${(abs.inMinutes % 60).toString().padLeft(2, '0')}';
      final withOffset = create('2026-11-26T09:00:00$text', duration: 'PT1H');

      expect(local['start'], utc(9));
      expect(inUtc['start'], utc(9));
      expect(withOffset['start'], utc(9));
    });

    test('entries.create refuses what the core refuses', () {
      expect(
        () => api.call('entries.create', {
          'project': web,
          'start': '2026-11-26T09:00:00',
        }),
        failsWith('validation', code: -32002),
      );
      expect(
        () => create('2026-11-26T09:00:00', end: '2026-11-26T08:00:00'),
        failsWith('validation', code: -32002),
      );
      expect(
        () => create('2026-11-26T09:00:00', duration: 'PT30S'),
        failsWith('validation', code: -32002),
      );
      expect(
        () => create('2026-11-26T09:00:00', duration: 'PT1H', project: 99),
        failsWith('not_found', code: -32003),
      );
      obj('projects.archive', {'id': docs});
      expect(
        () => create('2026-11-26T09:00:00', duration: 'PT1H', project: docs),
        failsWith('conflict', code: -32004),
      );
    });

    test('a bad timestamp or duration is an invalid param', () {
      expect(
        () => create('yesterday', duration: 'PT1H'),
        failsWith('validation', code: -32602),
      );
      expect(
        () => create('2026-11-26T09:00:00', duration: '1h'),
        failsWith('validation', code: -32602),
      );
      expect(
        () => create('2026-11-26T09:00:00', duration: 'P1D'),
        failsWith('validation', code: -32602),
      );
    });

    group('entries.list', () {
      setUp(() {
        create('2026-11-25T23:00:00', duration: 'PT1H', project: web);
        create('2026-11-26T08:00:00', duration: 'PT1H', project: web);
        create('2026-11-26T10:00:00', duration: 'PT1H', project: docs);
        create('2026-11-27T08:00:00', duration: 'PT1H', project: web);
      });

      test('lists the entries starting within the range, earliest first', () {
        final entries = list('entries.list', {
          'from': '2026-11-26T00:00:00',
          'to': '2026-11-27T00:00:00',
        });

        expect(entries.map((e) => e['start']), [utc(8), utc(10)]);
      });

      test('takes the range in UTC too', () {
        final entries = list('entries.list', {'from': utc(9), 'to': utc(23)});

        expect(entries.map((e) => e['start']), [utc(10)]);
      });

      test('narrows down to one project', () {
        final entries = list('entries.list', {
          'from': '2026-11-25T00:00:00',
          'to': '2026-11-28T00:00:00',
          'project': docs,
        });

        expect(entries.map((e) => e['project']).toSet(), {docs});
      });

      test('leaves out the running entry', () {
        clock.set(DateTime(2026, 11, 26, 12));
        obj('timer.start', {'project': web});

        final entries = list('entries.list', {
          'from': '2026-11-26T00:00:00',
          'to': '2026-11-27T00:00:00',
        });

        expect(entries, hasLength(2));
      });

      test('needs from and to', () {
        expect(
          () => api.call('entries.list', {'from': '2026-11-26T00:00:00'}),
          failsWith('validation', code: -32602),
        );
        expect(
          () => api.call('entries.list', {'to': '2026-11-26T00:00:00'}),
          failsWith('validation', code: -32602),
        );
      });
    });

    group('entries.update', () {
      late int id;

      setUp(() {
        id =
            create('2026-11-26T09:00:00', end: '2026-11-26T10:00:00')['id']!
                as int;
      });

      test('a new start moves the entry and keeps its duration', () {
        final entry = obj('entries.update', {
          'id': id,
          'start': '2026-11-26T10:30:00',
        });

        expect(entry['start'], utc(10, 30));
        expect(entry['end'], utc(11, 30));
      });

      test('a new end changes the end', () {
        final entry = obj('entries.update', {
          'id': id,
          'end': '2026-11-26T12:00:00',
        });

        expect(entry['start'], utc(9));
        expect(entry['duration'], 'PT3H');
      });

      test('a new duration moves the end', () {
        final entry = obj('entries.update', {'id': id, 'duration': 'PT45M'});

        expect(entry['start'], utc(9));
        expect(entry['end'], utc(9, 45));
      });

      test('two of the three are set as given, all three are refused', () {
        final entry = obj('entries.update', {
          'id': id,
          'start': '2026-11-26T14:00:00',
          'duration': 'PT2H',
        });
        expect(entry['start'], utc(14));
        expect(entry['end'], utc(16));

        expect(
          () => api.call('entries.update', {
            'id': id,
            'start': '2026-11-26T14:00:00',
            'end': '2026-11-26T15:00:00',
            'duration': 'PT1H',
          }),
          failsWith('validation', code: -32002),
        );
      });

      test('an end at or before the start is refused', () {
        expect(
          () => api.call('entries.update', {
            'id': id,
            'end': '2026-11-26T09:00:00',
          }),
          failsWith('validation', code: -32002),
        );
      });

      test('the note and the project change, an empty note removes it', () {
        expect(
          obj('entries.update', {'id': id, 'note': 'fix login'})['note'],
          'fix login',
        );
        expect(
          obj('entries.update', {'id': id, 'project': docs})['project'],
          docs,
        );
        expect(obj('entries.update', {'id': id, 'note': ''})['note'], isNull);
      });

      test('the running entry takes a note', () {
        clock.set(DateTime(2026, 11, 26, 12));
        final running = obj('timer.start', {'project': web});

        final entry = obj('entries.update', {
          'id': running['id'],
          'note': 'on it',
        });

        expect(entry['note'], 'on it');
        expect(entry['end'], isNull);
      });

      test('fails for an unknown entry or project', () {
        expect(
          () => api.call('entries.update', {'id': 999, 'note': 'x'}),
          failsWith('not_found', code: -32003),
        );
        expect(
          () => api.call('entries.update', {'id': id, 'project': 999}),
          failsWith('not_found'),
        );
      });
    });

    test('entries.delete removes an entry and returns null', () {
      final id = create('2026-11-26T09:00:00', duration: 'PT1H')['id'];

      expect(api.call('entries.delete', {'id': id}), isNull);

      expect(
        list('entries.list', {
          'from': '2026-11-26T00:00:00',
          'to': '2026-11-27T00:00:00',
        }),
        isEmpty,
      );
      expect(
        () => api.call('entries.delete', {'id': id}),
        failsWith('not_found'),
      );
    });

    test('an entry over midnight keeps its start day and shows its end', () {
      final entry = create('2026-11-26T23:00:00', end: '2026-11-27T01:00:00');

      expect(entry['start'], utc(23));
      expect(entry['end'], utc(1, 0, 27));
    });
  });
}
