const _minute = Duration.microsecondsPerMinute;

/// Rounds [time] to the nearest whole minute; half a minute rounds up.
DateTime roundToMinute(DateTime time) {
  final micros = time.microsecondsSinceEpoch;
  return DateTime.fromMicrosecondsSinceEpoch(
    (micros + _minute ~/ 2) ~/ _minute * _minute,
  );
}
