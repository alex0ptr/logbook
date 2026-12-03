import 'dart:io';

import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:logbook_sqlite/logbook_sqlite.dart';
import 'package:test/test.dart';

/// The facade on a real database file, closed and opened again as on an
/// app restart.
void main() {
  late Directory dir;
  late String path;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('logbook_restart');
    path = '${dir.path}/logbook.sqlite';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('the running entry and its elapsed time survive a restart', () {
    final clock = FakeClock(DateTime(2026, 11, 26, 9, 0, 20));
    final before = SqliteStore.open(path);
    final first = Logbook(store: before, clock: clock);
    final web = first.createProject('web');
    first.start(web.id);
    before.close();

    clock.set(DateTime(2026, 11, 26, 11, 45, 50));
    final after = SqliteStore.open(path);
    addTearDown(after.close);
    final second = Logbook(store: after, clock: clock);

    final status = second.status()!;
    expect(status.project, web);
    expect(status.entry.start, DateTime(2026, 11, 26, 9, 0));
    expect(status.elapsed, const Duration(hours: 2, minutes: 45));

    final entry = second.stop()!;
    expect(entry.end, DateTime(2026, 11, 26, 11, 46));
    expect(second.listEntries(), [entry]);
  });
}
