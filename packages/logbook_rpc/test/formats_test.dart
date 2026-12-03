import 'package:logbook_rpc/src/formats.dart';
import 'package:test/test.dart';

void main() {
  group('durations', () {
    test('are written normalized', () {
      for (final (duration, text) in [
        (Duration.zero, 'PT0S'),
        (const Duration(minutes: 45), 'PT45M'),
        (const Duration(minutes: 90), 'PT1H30M'),
        (const Duration(hours: 2), 'PT2H'),
        (const Duration(seconds: 90), 'PT1M30S'),
        (const Duration(hours: 1, minutes: 1, seconds: 1), 'PT1H1M1S'),
        (const Duration(hours: 100), 'PT100H'),
        (const Duration(seconds: 30), 'PT30S'),
        (const Duration(hours: -5), '-PT5H'),
        (const Duration(minutes: -90), '-PT1H30M'),
      ]) {
        expect(formatDuration(duration), text, reason: '$duration');
      }
    });

    test('are read with hours, minutes and seconds', () {
      for (final (text, duration) in [
        ('PT0S', Duration.zero),
        ('PT45M', const Duration(minutes: 45)),
        ('PT1H30M', const Duration(minutes: 90)),
        ('PT1H', const Duration(hours: 1)),
        ('PT30S', const Duration(seconds: 30)),
        ('PT1H1M1S', const Duration(hours: 1, minutes: 1, seconds: 1)),
        ('PT90M', const Duration(minutes: 90)),
        ('PT100H', const Duration(hours: 100)),
      ]) {
        expect(parseDuration(text), duration, reason: text);
      }
    });

    test('are rejected when they use anything else', () {
      for (final text in [
        '',
        'PT',
        'P1D',
        'P1DT1H',
        'PT1.5H',
        'PT1,5H',
        '1H',
        'pt1h',
        'PT-1H',
        'PT1M1H',
        'PT1H1H',
        '-PT1H',
        'PT1H ',
        'PT99999999999999999999H',
      ]) {
        expect(
          () => parseDuration(text),
          throwsFormatException,
          reason: '"$text"',
        );
      }
    });
  });

  group('timestamps', () {
    test('are written in UTC with Z and whole seconds', () {
      expect(
        formatTimestamp(DateTime.utc(2026, 11, 26, 8, 42)),
        '2026-11-26T08:42:00Z',
      );
      expect(
        formatTimestamp(DateTime.utc(2026, 11, 26, 8, 42, 7, 999, 500)),
        '2026-11-26T08:42:07Z',
      );
    });

    test('are written in UTC whatever the zone they come in', () {
      final local = DateTime.utc(2026, 7, 1, 12, 30).toLocal();

      expect(formatTimestamp(local), '2026-07-01T12:30:00Z');
    });

    test('are read as local time without a suffix', () {
      final time = parseTimestamp('2026-11-26T09:42:00');

      expect(time, DateTime(2026, 11, 26, 9, 42));
      expect(time.isUtc, isFalse);
    });

    test('may leave out the seconds', () {
      expect(parseTimestamp('2026-11-26T09:42'), DateTime(2026, 11, 26, 9, 42));
    });

    test('are read as UTC with Z', () {
      expect(
        parseTimestamp('2026-11-26T08:42:00Z').toUtc(),
        DateTime.utc(2026, 11, 26, 8, 42),
      );
    });

    test('are read with an explicit offset', () {
      expect(
        parseTimestamp('2026-11-26T09:42:00+01:00').toUtc(),
        DateTime.utc(2026, 11, 26, 8, 42),
      );
      expect(
        parseTimestamp('2026-11-26T09:42:00-05:30').toUtc(),
        DateTime.utc(2026, 11, 26, 15, 12),
      );
    });

    test('are rejected when malformed or impossible', () {
      for (final text in [
        '',
        '2026-11-26',
        '2026-11-26 09:42:00',
        '2026-11-26T09',
        '26-11-26T09:42:00',
        '2026-13-01T00:00:00',
        '2026-02-30T00:00:00',
        '2026-11-26T24:00:00',
        '2026-11-26T09:60:00',
        '2026-11-26T09:42:00+0100',
        '2026-11-26T09:42:00 Z',
        'yesterday',
      ]) {
        expect(
          () => parseTimestamp(text),
          throwsFormatException,
          reason: '"$text"',
        );
      }
    });
  });

  group('colors', () {
    test('are written as #rrggbb', () {
      expect(formatColor(0xFF2E86AB), '#2e86ab');
      expect(formatColor(0xFF000001), '#000001');
    });

    test('are read from #rrggbb in either case', () {
      expect(parseColor('#2E86AB'), 0xFF2E86AB);
      expect(parseColor('#2e86ab'), 0xFF2E86AB);
    });

    test('are rejected in any other form', () {
      for (final text in ['2e86ab', '#2e86a', '#2e86abcc', '#gggggg', '']) {
        expect(() => parseColor(text), throwsFormatException, reason: text);
      }
    });
  });
}
