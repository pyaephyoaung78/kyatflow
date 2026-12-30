abstract final class RecurrenceSchedule {
  static const frequencies = {'daily', 'weekly', 'monthly', 'yearly'};

  static DateTime nextOccurrence(
    DateTime current,
    String frequency, {
    required DateTime anchor,
  }) {
    if (!frequencies.contains(frequency)) {
      throw ArgumentError.value(frequency, 'frequency', 'Invalid frequency');
    }
    return switch (frequency) {
      'daily' => _dateLike(
        current,
        current.year,
        current.month,
        current.day + 1,
      ),
      'weekly' => _dateLike(
        current,
        current.year,
        current.month,
        current.day + 7,
      ),
      'monthly' => _nextMonth(current, anchor),
      'yearly' => _nextYear(current, anchor),
      _ => throw StateError('Frequency was already validated'),
    };
  }

  static DateTime firstOccurrenceAfter(
    DateTime firstDue,
    String frequency,
    DateTime reference,
  ) {
    if (firstDue.isAfter(reference)) return firstDue;
    // Jump directly to the reference period. Skipping a long pause should
    // never depend on the catch-up limit for actual database writes.
    final date = firstDue.isUtc ? reference.toUtc() : reference.toLocal();
    final year = date.year;
    final month = frequency == 'yearly' ? firstDue.month : date.month;
    final day = switch (frequency) {
      'daily' => date.day,
      'weekly' => date.day - (date.weekday - firstDue.weekday) % 7,
      'monthly' || 'yearly' => firstDue.day.clamp(1, _daysInMonth(year, month)),
      _ => throw ArgumentError.value(
        frequency,
        'frequency',
        'Invalid frequency',
      ),
    };
    final candidate = _dateLike(firstDue, year, month, day);
    return candidate.isAfter(reference)
        ? candidate
        : nextOccurrence(candidate, frequency, anchor: firstDue);
  }

  static DateTime _nextMonth(DateTime current, DateTime anchor) {
    final target = current.month == 12
        ? (year: current.year + 1, month: 1)
        : (year: current.year, month: current.month + 1);
    final day = anchor.day.clamp(1, _daysInMonth(target.year, target.month));
    return _dateLike(current, target.year, target.month, day);
  }

  static DateTime _nextYear(DateTime current, DateTime anchor) {
    final year = current.year + 1;
    final day = anchor.day.clamp(1, _daysInMonth(year, anchor.month));
    return _dateLike(current, year, anchor.month, day);
  }

  static int _daysInMonth(int year, int month) =>
      DateTime.utc(year, month + 1, 0).day;

  static DateTime _dateLike(DateTime source, int year, int month, int day) {
    if (source.isUtc) {
      return DateTime.utc(
        year,
        month,
        day,
        source.hour,
        source.minute,
        source.second,
        source.millisecond,
        source.microsecond,
      );
    }
    return DateTime(
      year,
      month,
      day,
      source.hour,
      source.minute,
      source.second,
      source.millisecond,
      source.microsecond,
    );
  }
}
