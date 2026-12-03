import 'package:logbook_core/logbook_core.dart';
import 'package:logbook_core/testing.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;
  late Logbook logbook;
  late int changes;

  setUp(() {
    clock = FakeClock(DateTime(2026, 11, 26, 9));
    logbook = Logbook(store: InMemoryStore(), clock: clock);
    changes = 0;
    logbook.changes.listen((_) => changes++);
  });

  tearDown(() => logbook.dispose());

  /// Lets the broadcast stream deliver what was added so far.
  Future<int> settled() => Future(() => changes);

  test('every successful write emits a change', () async {
    final web = logbook.createProject('web');
    logbook.start(web.id);
    clock.advance(const Duration(minutes: 5));
    logbook.stop();

    expect(await settled(), 3);
  });

  test('failed and empty operations emit nothing', () async {
    final web = logbook.createProject('web');
    expect(await settled(), 1);

    expect(
      () => logbook.createProject('WEB'),
      throwsA(isA<ConflictException>()),
    );
    expect(() => logbook.start(999), throwsA(isA<NotFoundException>()));
    logbook.stop();
    logbook.start(web.id);
    expect(await settled(), 2);

    logbook.start(web.id);
    expect(await settled(), 2);
  });
}
