import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late RecordingLog log;
  late Logbook logbook;
  late Project web;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 18));
    log = RecordingLog();
    logbook = Logbook(store: InMemoryStore(), clock: clock, log: log);
    web = logbook.createProject('acme/web');
  });

  tearDown(() => logbook.dispose());

  /// Books a completed entry on [web] with the given [externalIds].
  TimeEntry book({List<String>? externalIds}) => logbook.createEntry(
    web.id,
    start: DateTime(2026, 11, 26, 9),
    end: DateTime(2026, 11, 26, 10),
    externalIds: externalIds,
  );

  group('creating an entry', () {
    test('keeps the external IDs in the given order', () {
      final entry = book(externalIds: ['urn:cal:event/42', 'urn:cal:event/7']);

      expect(entry.externalIds, ['urn:cal:event/42', 'urn:cal:event/7']);
      expect(logbook.listEntries().single.externalIds, entry.externalIds);
    });

    test('has none unless it is given some', () {
      expect(book().externalIds, isEmpty);
      expect(book(externalIds: const []).externalIds, isEmpty);
    });

    test('is logged with the external IDs', () {
      final entry = book(externalIds: ['urn:cal:event/42', 'urn:cal:event/7']);

      expect(log.named('entry_created').single.fields, {
        'entry': entry.id,
        'project': web.id,
        'duration_s': 3600,
        'external_ids': 'urn:cal:event/42,urn:cal:event/7',
      });
    });
  });

  group('updating an entry', () {
    test('replaces all external IDs with the given ones', () {
      final entry = book(externalIds: ['a', 'b']);

      final updated = logbook.updateEntry(entry.id, externalIds: ['c']);

      expect(updated.externalIds, ['c']);
      expect(logbook.listEntries().single.externalIds, ['c']);
    });

    test('keeps them if none are given', () {
      final entry = book(externalIds: ['a', 'b']);

      final updated = logbook.updateEntry(entry.id, note: 'fix login');

      expect(updated.externalIds, ['a', 'b']);
    });

    test('removes them all with an empty list', () {
      final entry = book(externalIds: ['a', 'b']);

      final updated = logbook.updateEntry(entry.id, externalIds: const []);

      expect(updated.externalIds, isEmpty);
    });

    test('changes nothing else of the entry', () {
      final entry = book();

      final updated = logbook.updateEntry(entry.id, externalIds: ['a']);

      expect(updated.start, entry.start);
      expect(updated.end, entry.end);
      expect(updated.projectId, entry.projectId);
      expect(updated.note, entry.note);
    });

    test('moving or booking an entry elsewhere keeps its external IDs', () {
      final entry = book(externalIds: ['a']);
      final api = logbook.createProject('acme/api');

      final updated = logbook.updateEntry(
        entry.id,
        start: DateTime(2026, 11, 26, 11),
        note: 'x',
        projectId: api.id,
      );

      expect(updated.externalIds, ['a']);
    });

    test('the running entry takes them too', () {
      final running = logbook.start(web.id);

      logbook.updateEntry(running.id, externalIds: ['a']);

      expect(logbook.status()!.entry.externalIds, ['a']);
      clock.advance(const Duration(hours: 1));
      expect(logbook.stop()!.externalIds, ['a']);
    });

    test('is logged with the field and the new external IDs', () {
      final entry = book(externalIds: ['a']);

      logbook.updateEntry(entry.id, externalIds: ['b', 'c']);

      expect(log.named('entry_updated').single.fields, {
        'entry': entry.id,
        'changed': 'external_ids',
        'external_ids': 'b,c',
      });
    });

    test('is announced as a change', () async {
      final entry = book();
      final changes = <void>[];
      final subscription = logbook.changes.listen(changes.add);

      logbook.updateEntry(entry.id, externalIds: ['a']);
      await Future<void>.delayed(Duration.zero);

      expect(changes, hasLength(1));
      await subscription.cancel();
    });
  });

  group('what is accepted', () {
    test('trims each external ID', () {
      expect(book(externalIds: ['  a ']).externalIds, ['a']);
    });

    test('an ID of 128 characters and 16 IDs are the limit', () {
      final entry = book(
        externalIds: ['x' * 128, for (var i = 1; i < 16; i++) 'id-$i'],
      );

      expect(entry.externalIds, hasLength(16));
    });

    final refused = <String, List<String>>{
      'an empty ID': ['a', ''],
      'a blank ID': ['   '],
      'an ID with a line break': ['a\nb'],
      'an ID longer than 128 characters': ['x' * 129],
      'the same ID twice': ['a', 'b', 'a'],
      'the same ID twice once trimmed': ['a', ' a '],
      'more than 16 IDs': [for (var i = 0; i < 17; i++) 'id-$i'],
    };
    for (final MapEntry(key: name, value: ids) in refused.entries) {
      test('refuses $name, creating nothing', () {
        expect(
          () => book(externalIds: ids),
          throwsA(isA<ValidationException>()),
        );
        expect(logbook.listEntries(), isEmpty);
      });

      test('refuses $name, changing nothing', () {
        final entry = book(externalIds: ['keep']);

        expect(
          () => logbook.updateEntry(entry.id, externalIds: ids),
          throwsA(isA<ValidationException>()),
        );
        expect(logbook.listEntries().single.externalIds, ['keep']);
      });
    }
  });

  group('starting again', () {
    test('resume does not take over the external IDs', () {
      book(externalIds: ['a']);

      final resumed = logbook.resume();

      expect(resumed.externalIds, isEmpty);
    });

    test('starting a project does not give the entry external IDs', () {
      expect(logbook.start(web.id).externalIds, isEmpty);
    });

    test('pressing play on the running project keeps its external IDs', () {
      final running = logbook.start(web.id);
      logbook.updateEntry(running.id, externalIds: ['a']);

      expect(logbook.start(web.id, note: 'x').externalIds, ['a']);
    });
  });

  test('closing a break keeps the external IDs of the extended entry', () {
    final first = book(externalIds: ['a']);
    final second = logbook.createEntry(
      web.id,
      start: DateTime(2026, 11, 26, 10, 30),
      end: DateTime(2026, 11, 26, 11),
    );

    logbook.extendPreviousEntry(second.id);

    final extended = logbook.listEntries().first;
    expect(extended.id, first.id);
    expect(extended.end, DateTime(2026, 11, 26, 10, 30));
    expect(extended.externalIds, ['a']);
  });
}
