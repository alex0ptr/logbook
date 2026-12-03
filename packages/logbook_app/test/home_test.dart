import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logbook_app/src/home.dart';

void main() {
  final fallback = Directory('/support/folder');
  Future<Directory> support() async => fallback;

  test('is the application support folder without the variable', () async {
    expect(await logbookHome({}, fallback: support), fallback);
  });

  test('is the folder LOGBOOK_HOME names', () async {
    final home = await logbookHome({
      'LOGBOOK_HOME': '/work/logbook-dev',
    }, fallback: support);

    expect(home.path, '/work/logbook-dev');
  });

  test('ignores an empty variable', () async {
    expect(
      await logbookHome({'LOGBOOK_HOME': ''}, fallback: support),
      fallback,
    );
    expect(
      await logbookHome({'LOGBOOK_HOME': '  '}, fallback: support),
      fallback,
    );
  });

  test(
    'does not ask for the support folder when the variable is set',
    () async {
      var asked = false;

      await logbookHome(
        {'LOGBOOK_HOME': '/x'},
        fallback: () async {
          asked = true;
          return fallback;
        },
      );

      expect(asked, isFalse);
    },
  );

  test('makes a relative path absolute', () async {
    final home = await logbookHome({
      'LOGBOOK_HOME': 'dev/logbook',
    }, fallback: support);

    expect(home.path, startsWith('/'));
    expect(home.path, endsWith('/dev/logbook'));
  });

  test('has the name the tasks and the docs use', () {
    expect(homeVariable, 'LOGBOOK_HOME');
  });
}
