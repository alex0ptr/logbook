import 'dart:io';

import 'package:test/test.dart';

/// The core stays pure Dart: no Flutter, database, HTTP or adapter code.
///
/// Only these SDK libraries and the core's own files may be imported.
const _allowedDartLibraries = {
  'dart:async',
  'dart:collection',
  'dart:convert',
  'dart:core',
  'dart:math',
  'dart:typed_data',
};

final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

final _lib = Directory('lib').absolute;

void main() {
  test('logbook_core imports nothing but pure Dart and itself', () {
    final libraries = _lib
        .listSync(recursive: true)
        .whereType<File>()
        .where((file) => file.path.endsWith('.dart'));
    expect(libraries, isNotEmpty);

    final violations = [
      for (final file in libraries)
        for (final match in _directive.allMatches(file.readAsStringSync()))
          if (!_isAllowed(file, match.group(1)!))
            '${file.path}: ${match.group(1)}',
    ];

    expect(violations, isEmpty);
  });
}

bool _isAllowed(File file, String uri) {
  if (uri.startsWith('dart:')) return _allowedDartLibraries.contains(uri);
  if (uri.startsWith('package:')) {
    return uri.startsWith('package:logbook_core/');
  }
  // A relative import must stay within the core's lib folder.
  final target = file.parent.uri.resolve(uri).toFilePath();
  return target.startsWith('${_lib.path}/');
}
