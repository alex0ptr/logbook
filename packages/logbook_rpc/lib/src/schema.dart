import 'package:json_schema/json_schema.dart';

import 'formats.dart';

/// A JSON schema of the contract, ready to check values against. It may
/// refer to `#/components/schemas/<name>` in the contract's [schemas].
///
/// The checking is `package:json_schema` on JSON Schema draft 7, the
/// version OpenRPC uses, with the contract's own formats `date-time`,
/// `duration` and `color` read as the API reads them.
final class ContractSchema {
  /// Throws a [FormatException] if [schema] is not a valid schema or refers
  /// to something that does not exist.
  ContractSchema(
    Map<String, Object?> schema, {
    required Map<String, Object?> schemas,
  }) : _schema = JsonSchema.create(
         {
           ...schema,
           'components': {'schemas': schemas},
         },
         schemaVersion: SchemaVersion.draft7,
         customFormats: {
           'date-time': _format(parseTimestamp),
           'duration': _format(
             (v) => parseDuration(v.startsWith('-') ? v.substring(1) : v),
           ),
           'color': _format(parseColor),
         },
       );

  final JsonSchema _schema;

  /// What is wrong with [value], one message per problem; empty if it fits.
  List<String> problems(Object? value) => {
    for (final error in _schema.validate(value, validateFormats: true).errors)
      error.message,
  }.toList();

  /// A format check that fails where [parse] throws a [FormatException].
  static ValidationContext Function(ValidationContext, String) _format(
    void Function(String value) parse,
  ) => (context, value) {
    try {
      parse(value);
    } on FormatException catch (e) {
      context.addError(e.message);
    }
    return context;
  };
}
