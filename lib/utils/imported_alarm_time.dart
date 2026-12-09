final _explicitTime = RegExp(r'[T ]\d{2}:?\d{2}');

/// Parses an imported alarm timestamp only when it includes a time of day.
/// Throws [FormatException] for malformed nonempty timestamps.
DateTime? parseImportedAlarmTime(String? value) {
  final text = value?.trim();
  if (text == null || text.isEmpty) return null;

  final parsed = DateTime.parse(text);
  return _explicitTime.hasMatch(text) ? parsed : null;
}
