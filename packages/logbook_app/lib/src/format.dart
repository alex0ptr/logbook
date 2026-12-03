/// Display formats. English throughout, no locale lookups.
library;

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// `1:07` for an hour and seven minutes.
String formatDuration(Duration duration) =>
    '${duration.inHours}:${_two(duration.inMinutes.remainder(60))}';

/// `09:05`.
String formatTime(DateTime time) => '${_two(time.hour)}:${_two(time.minute)}';

/// `Thu, 26 Nov 2026`.
String formatDate(DateTime time) =>
    '${_weekdays[time.weekday - 1]}, ${time.day} ${_months[time.month - 1]} '
    '${time.year}';

/// `25 min` or `1 h 05 min`, for day totals and breaks.
String formatLength(Duration length) {
  final minutes = length.inMinutes;
  return minutes >= 60
      ? '${minutes ~/ 60} h ${_two(minutes % 60)} min'
      : '$minutes min';
}

final _timeOfDay = RegExp(r'^(\d{1,2}):(\d{2})$');
final _hoursMinutes = RegExp(r'^(\d+):(\d{2})$');

/// Reads `9:05` or `09:05` as [time] with its time of day replaced; throws a
/// [FormatException] if [text] is not such a time.
DateTime withTimeOfDay(DateTime time, String text) {
  final match = _timeOfDay.firstMatch(text.trim());
  final hour = int.tryParse(match?.group(1) ?? '');
  final minute = int.tryParse(match?.group(2) ?? '');
  if (hour == null || minute == null || hour > 23 || minute > 59) {
    throw const FormatException('Enter a time as hh:mm, e.g. 09:30.');
  }
  return DateTime(time.year, time.month, time.day, hour, minute);
}

/// Reads `1:30` as an hour and a half; throws a [FormatException] if [text]
/// is not a duration as `h:mm`.
Duration parseDuration(String text) {
  final match = _hoursMinutes.firstMatch(text.trim());
  final hours = int.tryParse(match?.group(1) ?? '');
  final minutes = int.tryParse(match?.group(2) ?? '');
  if (hours == null || minutes == null || minutes > 59) {
    throw const FormatException('Enter a duration as h:mm, e.g. 1:30.');
  }
  return Duration(hours: hours, minutes: minutes);
}

/// How many calendar days later [end] falls than [start]; zero on the same
/// day.
int daysLater(DateTime start, DateTime end) => DateTime.utc(
  end.year,
  end.month,
  end.day,
).difference(DateTime.utc(start.year, start.month, start.day)).inDays;

/// Reads `8:00` as an estimate of eight hours; empty text means no estimate
/// and gives [Duration.zero]. Throws a [FormatException] if [text] is not
/// such a duration.
Duration parseEstimate(String text) {
  if (text.trim().isEmpty) return Duration.zero;
  try {
    return parseDuration(text);
  } on FormatException {
    throw const FormatException('Enter an estimate as h:mm, e.g. 8:00.');
  }
}
