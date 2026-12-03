import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_rpc/logbook_rpc.dart';
import 'package:logbook_rpc/src/api.dart';
import 'package:logbook_rpc/src/schema.dart';
import 'package:test/test.dart';

/// A call to try on a method, with its state prepared by [setup].
final class Sample {
  const Sample(this._build, {this.setup, this.keep = const {}});

  /// A sample whose params never change.
  Sample.fixed(Map<String, Object?> params, {this.setup, this.keep = const {}})
    : _build = (() => params);

  final Map<String, Object?> Function() _build;
  final void Function(Logbook logbook, FakeClock clock)? setup;

  /// Optional params that cannot be left out of this sample, e.g. because
  /// the method needs one of two exclusive params.
  final Set<String> keep;

  /// The params of a call; built anew each time, so that a sample can use a
  /// name that is free.
  Map<String, Object?> get params => _build();
}

var _counter = 0;
String _freeName() => 'acme/new${_counter++}';

/// At least one call per method of the contract, with every parameter the
/// method has. A method added to the document without a sample here fails
/// the test below, so that the contract and the server cannot drift apart.
///
/// The fixtures: project 1 "acme/web" (estimate 4 h), project 2 "solo", and
/// entry 1 on project 1 from 09:00 to 10:00 on 2026-11-26.
final samples = <String, List<Sample>>{
  'rpc.discover': [Sample.fixed({})],
  'system.info': [Sample.fixed({})],
  'projects.list': [
    Sample.fixed({}),
    Sample.fixed({'includeArchived': true, 'search': 'a'}),
    Sample.fixed({
      'names': ['ACME/WEB', 'unknown'],
    }),
  ],
  'projects.create': [
    Sample(
      () => {'name': _freeName(), 'description': 'Shop', 'estimate': 'PT1H'},
    ),
  ],
  'projects.update': [
    Sample(
      () => {
        'id': 1,
        'name': _freeName(),
        'description': 'Relaunch',
        'estimate': 'PT2H',
      },
    ),
  ],
  'projects.archive': [
    Sample.fixed({'id': 2}),
  ],
  'projects.restore': [
    Sample.fixed({'id': 2}, setup: (l, c) => l.archiveProject(2)),
  ],
  'projects.setColor': [
    Sample.fixed({'id': 1, 'color': '#112233'}),
  ],
  'projects.reorder': [
    Sample.fixed({'block': 'project:2', 'before': 'group:acme'}),
  ],
  'groups.setColor': [
    Sample.fixed({'group': 'acme', 'color': '#445566'}),
  ],
  'entries.list': [
    Sample.fixed({
      'from': '2026-11-26T00:00:00',
      'to': '2026-11-27T00:00:00',
      'project': 1,
    }),
  ],
  'entries.create': [
    Sample.fixed(
      {
        'project': 1,
        'start': '2026-11-26T11:00:00',
        'end': '2026-11-26T12:00:00',
        'note': 'fix login',
        'externalIds': ['urn:cal:event/42', 'urn:cal:event/7'],
      },
      keep: {'end'},
    ),
    Sample.fixed(
      {'project': 1, 'start': '2026-11-26T13:00:00', 'duration': 'PT1H'},
      keep: {'duration'},
    ),
  ],
  'entries.update': [
    Sample.fixed({
      'id': 1,
      'start': '2026-11-26T09:30:00',
      'end': '2026-11-26T11:00:00',
      'note': 'fix login',
      'project': 2,
      'externalIds': ['urn:cal:event/42'],
    }),
    Sample.fixed({'id': 1, 'duration': 'PT45M'}),
    Sample.fixed({'id': 1, 'externalIds': <String>[]}),
  ],
  'entries.delete': [
    Sample.fixed({'id': 1}),
  ],
  'timer.start': [
    Sample.fixed({'project': 1, 'note': 'fix login'}),
  ],
  'timer.stop': [Sample.fixed({}), Sample.fixed({}, setup: _running)],
  'timer.status': [Sample.fixed({}), Sample.fixed({}, setup: _running)],
};

void _running(Logbook logbook, FakeClock clock) {
  logbook.start(1, note: 'fix login');
  clock.advance(const Duration(minutes: 5));
}

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late Api api;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    logbook.createProject(
      'acme/web',
      description: 'Relaunch',
      estimate: const Duration(hours: 4),
    );
    logbook.createProject('solo');
    logbook.createEntry(
      1,
      start: DateTime(2026, 11, 26, 9),
      end: DateTime(2026, 11, 26, 10),
    );
    api = Api(logbook: logbook, clock: clock);
  });

  tearDown(() => logbook.dispose());

  final methods = [
    for (final method in openRpcDocument['methods']! as List<Object?>)
      method! as Map<String, Object?>,
  ];
  final schemas =
      (openRpcDocument['components']! as Map<String, Object?>)['schemas']!
          as Map<String, Object?>;

  /// What is wrong with [value] against [schema] of the contract.
  List<String> problems(Object? value, Map<String, Object?> schema) =>
      ContractSchema(schema, schemas: schemas).problems(value);

  Map<String, Object?> resultSchema(Map<String, Object?> method) =>
      (method['result']! as Map<String, Object?>)['schema']!
          as Map<String, Object?>;
  List<Map<String, Object?>> params(Map<String, Object?> method) =>
      (method['params']! as List<Object?>).cast<Map<String, Object?>>();

  test('the document is OpenRPC for the Logbook API 1.2.0', () {
    expect(openRpcDocument['openrpc'], '1.3.2');
    final info = openRpcDocument['info']! as Map<String, Object?>;
    expect(info['title'], 'Logbook API');
    expect(info['version'], '1.2.0');
  });

  test('every method in the document is served, and every served one is '
      'in the document', () {
    final documented = {for (final m in methods) m['name']! as String};

    expect(api.methodNames.toSet(), documented);
    expect(documented, hasLength(methods.length), reason: 'duplicate names');
  });

  test('every method has a sample here', () {
    expect(samples.keys.toSet(), {for (final m in methods) m['name']});
  });

  test('method names are lowercase words joined by dots', () {
    for (final method in methods) {
      expect(
        method['name'],
        matches(RegExp(r'^[a-z]+\.[a-zA-Z]+$')),
        reason: '${method['name']}',
      );
    }
  });

  group('each method', () {
    for (final method in methods) {
      final name = method['name']! as String;

      test('$name: the samples use every documented parameter and succeed with '
          'a result of the declared shape', () {
        final used = <String>{};
        for (final sample in samples[name] ?? const <Sample>[]) {
          used.addAll(sample.params.keys);
          prepare(logbook, clock, sample);

          final result = api.call(name, sample.params);

          expect(
            problems(result, resultSchema(method)),
            isEmpty,
            reason: '$name ${sample.params} -> $result',
          );
        }
        expect(used, containsAll(params(method).map((p) => p['name'])));
      });

      test('$name: a required parameter cannot be left out', () {
        for (final sample in samples[name] ?? const <Sample>[]) {
          for (final param in params(
            method,
          ).where((p) => p['required'] == true)) {
            prepare(logbook, clock, sample);
            final without = {...sample.params}..remove(param['name']);

            expect(
              () => api.call(name, without),
              throwsA(
                isA<RpcException>()
                    .having((e) => e.code, 'code', -32602)
                    .having(
                      (e) => e.message,
                      'message',
                      contains('${param['name']}'),
                    ),
              ),
              reason: '$name without ${param['name']}',
            );
          }
        }
      });

      test('$name: an optional parameter may be left out', () {
        for (final sample in samples[name] ?? const <Sample>[]) {
          for (final param in params(method).where(
            (p) => p['required'] != true && !sample.keep.contains(p['name']),
          )) {
            prepare(logbook, clock, sample);
            final without = {...sample.params}..remove(param['name']);

            expect(
              problems(api.call(name, without), resultSchema(method)),
              isEmpty,
              reason: '$name without ${param['name']}',
            );
          }
        }
      });

      test('$name: a parameter that is not documented is refused', () {
        for (final sample in samples[name] ?? const <Sample>[]) {
          prepare(logbook, clock, sample);

          expect(
            () => api.call(name, {...sample.params, 'bogus': 1}),
            throwsA(
              isA<RpcException>()
                  .having((e) => e.code, 'code', -32602)
                  .having((e) => e.message, 'message', contains('bogus')),
            ),
          );
        }
      });
    }
  });

  test('every parameter and result has a schema that can be resolved', () {
    for (final method in methods) {
      for (final param in params(method)) {
        expect(param['name'], isA<String>());
        expect(param['required'], isA<bool>(), reason: '${method['name']}');
        expect(
          () => ContractSchema(
            param['schema']! as Map<String, Object?>,
            schemas: schemas,
          ),
          returnsNormally,
        );
      }
      expect(
        () => ContractSchema(resultSchema(method), schemas: schemas),
        returnsNormally,
      );
    }
  });
}

/// Brings the shared fixtures to the state a sample starts from.
void prepare(Logbook logbook, FakeClock clock, Sample sample) {
  // Samples run one after another on the same fixtures: whatever the last
  // one left running is stopped, then this sample's own setup runs.
  logbook.stop();
  sample.setup?.call(logbook, clock);
}
