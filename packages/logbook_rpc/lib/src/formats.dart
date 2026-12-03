/// The text formats of the API: ISO 8601 durations and timestamps and
/// `#rrggbb` colors. Times go in as local time, UTC or with an offset and
/// come out as UTC with `Z` (ADR-0002).
library;

String _two(int n) => n.toString().padLeft(2, '0');

/// Writes [duration] as an ISO 8601 duration limited to `PT` with hours,
/// minutes and seconds, normalized: `PT1H30M`, `PT45M`, `PT0S`. A negative
/// duration, which only an offset from UTC can be, gets a leading `-`.
String formatDuration(Duration duration) {
  final negative = duration.isNegative;
  final seconds = duration.abs().inSeconds;
  final hours = seconds ~/ 3600;
  final minutes = seconds % 3600 ~/ 60;
  final rest = seconds % 60;
  final text = StringBuffer(negative ? '-PT' : 'PT');
  if (hours > 0) text.write('${hours}H');
  if (minutes > 0) text.write('${minutes}M');
  if (rest > 0 || seconds == 0) text.write('${rest}S');
  return text.toString();
}

final _duration = RegExp(r'^PT(?:(\d{1,9})H)?(?:(\d{1,9})M)?(?:(\d{1,9})S)?$');

/// Reads an ISO 8601 duration limited to `PT` with hours, minutes and
/// seconds, such as `PT1H30M`, `PT45M` or `PT30S`.
///
/// Throws a [FormatException] for anything else.
Duration parseDuration(String text) {
  final match = _duration.firstMatch(text);
  if (match == null || text == 'PT' || text.endsWith('T')) {
    throw FormatException(
      'Not a duration of hours, minutes and seconds, such as PT1H30M.',
      text,
    );
  }
  int part(int group) => int.parse(match.group(group) ?? '0');
  return Duration(hours: part(1), minutes: part(2), seconds: part(3));
}

/// Writes [time] in UTC with `Z` and whole seconds: `2026-11-26T08:42:00Z`.
String formatTimestamp(DateTime time) {
  final utc = time.toUtc();
  return '${utc.year.toString().padLeft(4, '0')}-${_two(utc.month)}-'
      '${_two(utc.day)}T${_two(utc.hour)}:${_two(utc.minute)}:'
      '${_two(utc.second)}Z';
}

final _timestamp = RegExp(
  r'^(\d{4})-(\d\d)-(\d\d)T(\d\d):(\d\d)(?::(\d\d)(?:\.\d+)?)?'
  r'(Z|[+-]\d\d:\d\d)?$',
);

/// Reads a timestamp as ISO 8601 local time without a suffix, as UTC with
/// `Z`, or with an explicit offset such as `+01:00`. The result is a local
/// [DateTime] for the same moment.
///
/// Throws a [FormatException] for anything else, including dates that do
/// not exist.
DateTime parseTimestamp(String text) {
  final match = _timestamp.firstMatch(text);
  FormatException problem() => FormatException(
    'Not a timestamp such as 2026-11-26T09:42:00, 2026-11-26T08:42:00Z or '
    '2026-11-26T09:42:00+01:00.',
    text,
  );
  if (match == null) throw problem();
  int part(int group) => int.parse(match.group(group) ?? '0');
  final (year, month, day, hour, minute, second) = (
    part(1),
    part(2),
    part(3),
    part(4),
    part(5),
    part(6),
  );
  final suffix = match.group(7);
  final wall = DateTime.utc(year, month, day, hour, minute, second);
  // DateTime rolls impossible values over, e.g. 30 February to 2 March.
  if (wall.year != year ||
      wall.month != month ||
      wall.day != day ||
      wall.hour != hour ||
      wall.minute != minute ||
      wall.second != second) {
    throw problem();
  }
  if (suffix == null) {
    return DateTime(year, month, day, hour, minute, second);
  }
  if (suffix == 'Z') return wall.toLocal();
  final sign = suffix.startsWith('-') ? -1 : 1;
  final offsetHours = int.parse(suffix.substring(1, 3));
  final offsetMinutes = int.parse(suffix.substring(4, 6));
  if (offsetHours > 23 || offsetMinutes > 59) throw problem();
  final offset = Duration(hours: offsetHours, minutes: offsetMinutes) * sign;
  return wall.subtract(offset).toLocal();
}

/// Writes an opaque ARGB color as `#rrggbb`.
String formatColor(int color) =>
    '#${(color & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

final _color = RegExp(r'^#[0-9a-fA-F]{6}$');

/// Reads `#rrggbb` as an opaque ARGB color.
///
/// Throws a [FormatException] for any other form.
int parseColor(String text) {
  if (!_color.hasMatch(text)) {
    throw FormatException('Not a color such as #2e86ab.', text);
  }
  return 0xFF000000 | int.parse(text.substring(1), radix: 16);
}
