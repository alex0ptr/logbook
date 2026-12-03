import 'package:logbook_rpc/src/schema.dart';
import 'package:test/test.dart';

void main() {
  const schemas = <String, Object?>{
    'Point': {
      'type': 'object',
      'properties': {
        'x': {'type': 'integer'},
        'y': {'type': 'integer'},
      },
      'required': ['x', 'y'],
      'additionalProperties': false,
    },
  };

  List<String> check(Object? value, Map<String, Object?> schema) =>
      ContractSchema(schema, schemas: schemas).problems(value);

  test('accepts a value that fits and reports none', () {
    expect(check('a', {'type': 'string'}), isEmpty);
    expect(check(3, {'type': 'integer'}), isEmpty);
    expect(check(3.0, {'type': 'integer'}), isEmpty);
    expect(check(true, {'type': 'boolean'}), isEmpty);
    expect(check(null, {'type': 'null'}), isEmpty);
    expect(check([1], {'type': 'array'}), isEmpty);
  });

  test('reports a value of the wrong type', () {
    expect(check(3, {'type': 'string'}), isNotEmpty);
    expect(check(3.5, {'type': 'integer'}), isNotEmpty);
    expect(check('3', {'type': 'integer'}), isNotEmpty);
    expect(check(null, {'type': 'string'}), isNotEmpty);
  });

  test('allows a list of types', () {
    const schema = {
      'type': ['string', 'null'],
    };

    expect(check(null, schema), isEmpty);
    expect(check('x', schema), isEmpty);
    expect(check(1, schema), isNotEmpty);
  });

  test('checks properties, required and additional properties', () {
    const schema = {r'$ref': '#/components/schemas/Point'};

    expect(check({'x': 1, 'y': 2}, schema), isEmpty);
    expect(check({'x': 1}, schema).join(), contains('y'));
    expect(check({'x': 1, 'y': 'a'}, schema), isNotEmpty);
    expect(check({'x': 1, 'y': 2, 'z': 3}, schema).join(), contains('z'));
  });

  test('checks the items of an array', () {
    const schema = {
      'type': 'array',
      'items': {r'$ref': '#/components/schemas/Point'},
    };

    expect(
      check([
        {'x': 1, 'y': 2},
      ], schema),
      isEmpty,
    );
    expect(
      check([
        {'x': 1, 'y': 2},
        {'x': 1},
      ], schema),
      isNotEmpty,
    );
  });

  test('checks enum, range and length', () {
    expect(
      check('a', {
        'enum': ['a', 'b'],
      }),
      isEmpty,
    );
    expect(
      check('c', {
        'enum': ['a', 'b'],
      }),
      isNotEmpty,
    );
    expect(check(5, {'type': 'integer', 'minimum': 1, 'maximum': 5}), isEmpty);
    expect(check(0, {'type': 'integer', 'minimum': 1}), isNotEmpty);
    expect(check(6, {'type': 'integer', 'maximum': 5}), isNotEmpty);
    expect(check('abc', {'type': 'string', 'maxLength': 2}), isNotEmpty);
    expect(check('', {'type': 'string', 'minLength': 1}), isNotEmpty);
  });

  test('checks the number and the uniqueness of items', () {
    const schema = {
      'type': 'array',
      'maxItems': 2,
      'uniqueItems': true,
      'items': {'type': 'string'},
    };

    expect(check(<String>[], schema), isEmpty);
    expect(check(['a', 'b'], schema), isEmpty);
    expect(check(['a', 'b', 'c'], schema), isNotEmpty);
    expect(check(['a', 'a'], schema), isNotEmpty);
  });

  test('checks one of several schemas', () {
    const schema = {
      'oneOf': [
        {'type': 'null'},
        {r'$ref': '#/components/schemas/Point'},
      ],
    };

    expect(check(null, schema), isEmpty);
    expect(check({'x': 1, 'y': 2}, schema), isEmpty);
    expect(check('a', schema), isNotEmpty);
  });

  test('checks the formats of the API', () {
    const date = {'type': 'string', 'format': 'date-time'};
    const duration = {'type': 'string', 'format': 'duration'};
    const color = {'type': 'string', 'format': 'color'};

    expect(check('2026-11-26T08:42:00Z', date), isEmpty);
    expect(check('2026-11-26T09:42:00', date), isEmpty);
    expect(check('yesterday', date), isNotEmpty);
    expect(check('PT1H30M', duration), isEmpty);
    expect(check('-PT1H', duration), isEmpty);
    expect(check('1h', duration), isNotEmpty);
    expect(check('#2e86ab', color), isEmpty);
    expect(check('blue', color), isNotEmpty);
  });

  test('fails on a reference it cannot resolve', () {
    expect(
      () => check(1, {r'$ref': '#/components/schemas/Nope'}),
      throwsFormatException,
    );
  });
}
