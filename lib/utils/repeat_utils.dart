typedef DateTimeBuilder = DateTime Function(
    int year, int month, int day, int hour, int minute, int second);

class RepeatUtils {
  RepeatUtils._();

  static DateTime _date(DateTimeBuilder? builder, int year, int month, int day,
          int hour, int minute, int second) =>
      (builder ?? DateTime.new)(year, month, day, hour, minute, second);

  static const int dailySentinel = -1;
  static const int monthlySentinel = -2;

  static List<int> normalizeRepeatDays(List<int>? repeatDays) {
    if (repeatDays == null || repeatDays.isEmpty) {
      return const [];
    }
    if (repeatDays.contains(dailySentinel)) {
      return const [dailySentinel];
    }

    if (repeatDays.contains(monthlySentinel)) {
      return const [monthlySentinel];
    }
    final normalized = repeatDays
        .where((day) => day >= 0 && day <= 6)
        .toSet()
        .toList()
      ..sort();
    return normalized;
  }

  static bool isDaily(List<int>? repeatDays) {
    return normalizeRepeatDays(repeatDays).contains(dailySentinel);
  }

  static bool isWeekly(List<int>? repeatDays) {
    final normalized = normalizeRepeatDays(repeatDays);
    return normalized.isNotEmpty && normalized.first >= 0;
  }

  static bool isMonthly(List<int>? repeatDays) =>
      normalizeRepeatDays(repeatDays).contains(monthlySentinel);

  static bool isRepeating(List<int>? repeatDays) {
    return normalizeRepeatDays(repeatDays).isNotEmpty;
  }

  static String repeatType(List<int>? repeatDays) {
    if (isDaily(repeatDays)) return 'daily';
    if (isMonthly(repeatDays)) return 'monthly';
    if (isWeekly(repeatDays)) return 'weekly';
    return 'none';
  }

  static DateTime? nextOccurrence(
    DateTime alarmTime,
    List<int>? repeatDays, {
    DateTime? now,
    int? monthlyDay,
    DateTimeBuilder? calendarDate,
  }) {
    final reference = now ?? DateTime.now();
    final normalized = normalizeRepeatDays(repeatDays);
    if (normalized.isEmpty) {
      return alarmTime.isAfter(reference) ? alarmTime : null;
    }

    if (normalized.contains(dailySentinel)) {
      return nextDailyOccurrence(alarmTime,
          now: reference, calendarDate: calendarDate);
    }
    if (isMonthly(normalized)) {
      return nextMonthlyOccurrence(alarmTime,
          now: reference, monthlyDay: monthlyDay, calendarDate: calendarDate);
    }
    return _nextWeeklyOccurrence(alarmTime, normalized,
        now: reference, calendarDate: calendarDate);
  }

  static DateTime nextMonthlyOccurrence(DateTime alarmTime,
      {DateTime? now, int? monthlyDay, DateTimeBuilder? calendarDate}) {
    final current = now ?? DateTime.now();
    // The selected first reminder is a lower bound for monthly recurrences.
    final reference = current.isBefore(alarmTime)
        ? alarmTime.subtract(const Duration(microseconds: 1))
        : current;
    final day = (monthlyDay ?? alarmTime.day).clamp(1, 31);
    DateTime inMonth(int year, int month) {
      final lastDay = DateTime(year, month + 1, 0).day;
      return _date(calendarDate, year, month, day.clamp(1, lastDay),
          alarmTime.hour, alarmTime.minute, alarmTime.second);
    }

    final candidate = inMonth(reference.year, reference.month);
    return candidate.isAfter(reference)
        ? candidate
        : inMonth(reference.year, reference.month + 1);
  }

  static List<DateTime> monthlyOccurrences(DateTime alarmTime,
      {DateTime? now,
      int? monthlyDay,
      int months = 12,
      DateTimeBuilder? calendarDate}) {
    var reference = now ?? DateTime.now();
    return List.generate(months, (_) {
      final next = nextMonthlyOccurrence(alarmTime,
          now: reference, monthlyDay: monthlyDay, calendarDate: calendarDate);
      reference = next;
      return next;
    });
  }

  static DateTime nextDailyOccurrence(
    DateTime alarmTime, {
    DateTime? now,
    DateTimeBuilder? calendarDate,
  }) {
    final reference = now ?? DateTime.now();
    var candidate = _date(
      calendarDate,
      reference.year,
      reference.month,
      reference.day,
      alarmTime.hour,
      alarmTime.minute,
      alarmTime.second,
    );
    if (!candidate.isAfter(reference)) {
      candidate = _date(
        calendarDate,
        candidate.year,
        candidate.month,
        candidate.day + 1,
        alarmTime.hour,
        alarmTime.minute,
        alarmTime.second,
      );
    }
    return candidate;
  }

  static List<DateTime> dailyOccurrences(
    DateTime alarmTime, {
    DateTime? now,
    int days = 30,
    DateTimeBuilder? calendarDate,
  }) {
    final first =
        nextDailyOccurrence(alarmTime, now: now, calendarDate: calendarDate);
    return List<DateTime>.generate(
      days,
      (offset) => _date(
        calendarDate,
        first.year,
        first.month,
        first.day + offset,
        alarmTime.hour,
        alarmTime.minute,
        alarmTime.second,
      ),
    );
  }

  static DateTime? _nextWeeklyOccurrence(
    DateTime alarmTime,
    List<int> normalizedDays, {
    required DateTime now,
    DateTimeBuilder? calendarDate,
  }) {
    if (normalizedDays.isEmpty) {
      return null;
    }

    for (var offset = 0; offset <= 7; offset++) {
      final candidate = _date(
        calendarDate,
        now.year,
        now.month,
        now.day + offset,
        alarmTime.hour,
        alarmTime.minute,
        alarmTime.second,
      );
      final dayIndex = candidate.weekday - 1;
      if (normalizedDays.contains(dayIndex) && candidate.isAfter(now)) {
        return candidate;
      }
    }

    return null;
  }
}
