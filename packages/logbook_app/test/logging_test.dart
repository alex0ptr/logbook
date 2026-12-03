import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/logging.dart';

class _Lines implements LogSink {
  final lines = <String>[];

  @override
  bool write(String line) {
    lines.add(line);
    return false;
  }
}

void main() {
  group('Logger', () {
    late _Lines sink;
    late Logger logger;

    setUp(() {
      sink = _Lines();
      logger = Logger(level: parseLogLevel('info'), sink: sink);
    });

    test('writes one logfmt line per event', () {
      logger.info('started', {'schema': 3, 'api': true});

      expect(
        sink.lines.single,
        matches(
          RegExp(r'^time=\S+Z level=info event=started schema=3 api=true$'),
        ),
      );
    });

    test('writes the time of the event in UTC, to the second', () {
      final before = DateTime.now().toUtc().subtract(
        const Duration(seconds: 1),
      );

      logger.info('started');

      final time = RegExp(r'^time=(\S+) ').firstMatch(sink.lines.single)![1]!;
      expect(time, matches(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$')));
      final parsed = DateTime.parse(time);
      expect(parsed.isUtc, isTrue);
      expect(parsed.isBefore(before), isFalse);
      expect(parsed.isAfter(DateTime.now().toUtc()), isFalse);
    });

    test('quotes values with spaces, quotes, equals signs or nothing', () {
      logger.info('opened', {
        'path': '/Users/me/My Data/l.sqlite',
        'quote': 'say "hi"',
        'sum': 'a=b',
        'empty': '',
        'plain': '/tmp/l.sqlite',
      });

      expect(
        sink.lines.single,
        endsWith(
          'path="/Users/me/My Data/l.sqlite" quote="say \\"hi\\"" '
          'sum="a=b" empty="" plain=/tmp/l.sqlite',
        ),
      );
    });

    test('keeps every event on one line', () {
      logger.error('failed', {'reason': 'one\ntwo\r\nthree\\'});

      expect(sink.lines.single, contains(r'reason="one\ntwo\r\nthree\\"'));
      expect(sink.lines.single, isNot(contains('\n')));
    });

    test('writes durations as milliseconds', () {
      logger.info('call', {
        'took_ms': const Duration(milliseconds: 42).inMilliseconds,
      });

      expect(sink.lines.single, endsWith('took_ms=42'));
    });

    test('drops events below its level', () {
      logger.debug('noise');
      logger.info('kept');
      logger.warn('kept');
      logger.error('kept');

      expect(sink.lines.length, 3);
      expect(sink.lines.first, contains('level=info'));
    });

    test('a debug logger keeps everything', () {
      logger = Logger(level: parseLogLevel('debug'), sink: sink);

      logger.debug('noise');

      expect(sink.lines.single, contains('level=debug'));
    });

    test('an error logger keeps only errors', () {
      logger = Logger(level: parseLogLevel('error'), sink: sink);

      logger.warn('no');
      logger.error('yes');

      expect(sink.lines.length, 1);
    });

    test('refuses a field name that is not a plain key', () {
      expect(() => logger.info('x', {'bad key': 1}), throwsArgumentError);
      expect(() => logger.info('x', {'a=b': 1}), throwsArgumentError);
    });

    test('levels are read by name', () {
      logger = Logger(level: parseLogLevel('warn'), sink: sink);

      logger.info('no');
      logger.warn('yes');

      expect(sink.lines.single, contains('level=warn event=yes'));
      expect(() => parseLogLevel('loud'), throwsArgumentError);
    });
  });

  group('RotatingFileSink', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('logbook_logs'));
    tearDown(() => dir.deleteSync(recursive: true));

    List<String> names() =>
        dir.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

    test('creates the folder and appends lines', () {
      final nested = Directory('${dir.path}/logs');
      final sink = RotatingFileSink(nested);

      sink.write('one');
      sink.write('two');

      expect(
        File('${nested.path}/logbook.log').readAsStringSync(),
        'one\ntwo\n',
      );
    });

    test('keeps what an earlier run wrote', () {
      RotatingFileSink(dir).write('first run');

      RotatingFileSink(dir).write('second run');

      expect(
        File('${dir.path}/logbook.log').readAsStringSync(),
        'first run\nsecond run\n',
      );
    });

    test('rotates before a line would pass the limit', () {
      final sink = RotatingFileSink(dir, maxBytes: 20);

      sink.write('aaaaaaaaa'); // 10 bytes with the newline
      sink.write('bbbbbbbbb'); // 20 bytes: still fits
      sink.write('ccccccccc'); // would pass 20: rotate first

      expect(File('${dir.path}/logbook.log').readAsStringSync(), 'ccccccccc\n');
      expect(
        File('${dir.path}/logbook.log.1').readAsStringSync(),
        'aaaaaaaaa\nbbbbbbbbb\n',
      );
    });

    test('keeps three old files and drops the oldest', () {
      final sink = RotatingFileSink(dir, maxBytes: 10);

      for (final line in [
        '1111111111',
        '2222222222',
        '3333333333',
        '4444444444',
        '5555555555',
      ]) {
        sink.write(line.substring(0, 9));
      }

      expect(names(), [
        'logbook.log',
        'logbook.log.1',
        'logbook.log.2',
        'logbook.log.3',
      ]);
      expect(File('${dir.path}/logbook.log').readAsStringSync(), '555555555\n');
      expect(
        File('${dir.path}/logbook.log.1').readAsStringSync(),
        '444444444\n',
      );
      expect(
        File('${dir.path}/logbook.log.3').readAsStringSync(),
        '222222222\n',
      );
    });

    test('tells when it started a new file', () {
      final sink = RotatingFileSink(dir, maxBytes: 20);

      expect(sink.write('aaaaaaaaa'), isFalse);
      expect(sink.write('bbbbbbbbb'), isFalse);
      expect(sink.write('ccccccccc'), isTrue);
    });

    test('the logger notes a rotation right after the first line of the new '
        'file', () {
      final logger = Logger(
        level: parseLogLevel('info'),
        sink: RotatingFileSink(dir, maxBytes: 200),
      );

      for (var i = 0; i < 6; i++) {
        logger.info('something_happened', {'number': i});
      }

      final lines = File('${dir.path}/logbook.log').readAsLinesSync();
      expect(lines[0], contains('event=something_happened'));
      expect(lines[1], contains('level=info event=log_rotated'));
      expect(File('${dir.path}/logbook.log.1').existsSync(), isTrue);
    });

    test('rotates by default at 5 MB', () {
      expect(RotatingFileSink.defaultMaxBytes, 5 * 1024 * 1024);
      expect(RotatingFileSink.defaultKeep, 3);
    });
  });
}
