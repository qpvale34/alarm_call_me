import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:easy_localization/easy_localization.dart'; // Added
// Added for DateFormat

/// Enhanced neumorphic date picker with 3D effects
class NeumorphicDateTimePicker {
  /// Show neumorphic date picker dialog
  static Future<DateTime?> showDatePicker({
    required BuildContext context,
    required DateTime initialDate,
    DateTime? firstDate,
    DateTime? lastDate,
  }) async {
    firstDate ??= DateTime.now();
    lastDate ??= DateTime.now().add(const Duration(days: 365));

    return showDialog<DateTime>(
      context: context,
      builder: (context) => _NeumorphicDatePickerDialog(
        initialDate: initialDate,
        firstDate: firstDate!,
        lastDate: lastDate!,
      ),
    );
  }

  /// Show neumorphic time picker dialog
  static Future<TimeOfDay?> showTimePicker({
    required BuildContext context,
    required TimeOfDay initialTime,
  }) async {
    return showDialog<TimeOfDay>(
      context: context,
      builder: (context) => _NeumorphicTimePickerDialog(
        initialTime: initialTime,
      ),
    );
  }
}

class _NeumorphicDatePickerDialog extends StatefulWidget {
  final DateTime initialDate;
  final DateTime firstDate;
  final DateTime lastDate;

  const _NeumorphicDatePickerDialog({
    required this.initialDate,
    required this.firstDate,
    required this.lastDate,
  });

  @override
  State<_NeumorphicDatePickerDialog> createState() =>
      _NeumorphicDatePickerDialogState();
}

class _NeumorphicDatePickerDialogState
    extends State<_NeumorphicDatePickerDialog> {
  late DateTime _selectedDate;
  late int _displayedMonth;
  late int _displayedYear;

  // Static lists removed - using DateFormat instead

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate;
    _displayedMonth = widget.initialDate.month;
    _displayedYear = widget.initialDate.year;
  }

  void _previousMonth() {
    setState(() {
      if (_displayedMonth == 1) {
        _displayedMonth = 12;
        _displayedYear--;
      } else {
        _displayedMonth--;
      }
    });
  }

  void _nextMonth() {
    setState(() {
      if (_displayedMonth == 12) {
        _displayedMonth = 1;
        _displayedYear++;
      } else {
        _displayedMonth++;
      }
    });
  }

  List<int?> _getDaysInMonth() {
    final firstDay = DateTime(_displayedYear, _displayedMonth, 1);
    final lastDay = DateTime(_displayedYear, _displayedMonth + 1, 0);
    final daysInMonth = lastDay.day;
    // Monday = 1, Sunday = 7
    final startWeekday = (firstDay.weekday - 1) % 7;

    List<int?> days = [];
    // Add empty cells for days before the 1st
    for (int i = 0; i < startWeekday; i++) {
      days.add(null);
    }
    // Add actual days
    for (int i = 1; i <= daysInMonth; i++) {
      days.add(i);
    }
    return days;
  }

  @override
  Widget build(BuildContext context) {
    final days = _getDaysInMonth();

    return Dialog(
      backgroundColor: Colors.transparent,
      child: Neumorphic(
        style: NeumorphicStyle(
          depth: 8,
          intensity: 0.65,
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(20)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header with month/year navigation
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  NeumorphicButton(
                    onPressed: _previousMonth,
                    style: NeumorphicStyle(
                      depth: 4,
                      color: Theme.of(context).scaffoldBackgroundColor,
                      boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(12)),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: const Icon(Icons.chevron_left, color: Colors.grey),
                  ),
                  Text(
                    DateFormat('MMMM yyyy', context.locale.toString())
                        .format(DateTime(_displayedYear, _displayedMonth)),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).textTheme.bodyLarge?.color,
                    ),
                  ),
                  NeumorphicButton(
                    onPressed: _nextMonth,
                    style: NeumorphicStyle(
                      depth: 4,
                      color: Theme.of(context).scaffoldBackgroundColor,
                      boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(12)),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: const Icon(Icons.chevron_right, color: Colors.grey),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Day headers
              // Day headers
              Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: List.generate(7, (index) {
                    // Start from Monday (1) to Sunday (7). But DateTime logic might vary.
                    // Let's rely on DateFormat.dateSymbols.SHORTWEEKDAYS
                    // Note: DateFormat's week usually starts on Sunday (index 0).
                    // We want Mon-Sun.
                    // A safe way is to generate dates for a known week (e.g., Jan 5 2026 is Monday)
                    // and format them.
                    final date =
                        DateTime(2026, 1, 5 + index); // Jan 5 is Monday
                    final dayName =
                        DateFormat.E(context.locale.toString()).format(date);
                    return SizedBox(
                      width: 36,
                      child: Text(
                        dayName,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade600,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    );
                  })),
              const SizedBox(height: 8),

              // Calendar grid
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  childAspectRatio: 1,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                ),
                itemCount: days.length,
                itemBuilder: (context, index) {
                  final day = days[index];
                  if (day == null) return const SizedBox();

                  final date = DateTime(_displayedYear, _displayedMonth, day);
                  final isSelected = date.year == _selectedDate.year &&
                      date.month == _selectedDate.month &&
                      date.day == _selectedDate.day;
                  final isToday = date.year == DateTime.now().year &&
                      date.month == DateTime.now().month &&
                      date.day == DateTime.now().day;
                  final isDisabled = date.isBefore(widget.firstDate) ||
                      date.isAfter(widget.lastDate);

                  return GestureDetector(
                    onTap: isDisabled
                        ? null
                        : () => setState(() => _selectedDate = date),
                    child: Neumorphic(
                      style: NeumorphicStyle(
                        depth: isSelected ? -3 : 2,
                        intensity: 0.6,
                        color: isSelected
                            ? Colors.pinkAccent
                            : Theme.of(context).scaffoldBackgroundColor,
                        boxShape: NeumorphicBoxShape.roundRect(
                            BorderRadius.circular(8)),
                      ),
                      child: Center(
                        child: Text(
                          '$day',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: isDisabled
                                ? Colors.grey.shade400
                                : isSelected
                                    ? Colors.white
                                    : isToday
                                        ? Colors.pinkAccent
                                        : Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.color,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),

              // Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'picker.cancel'.tr(),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                  ),
                  const SizedBox(width: 16),
                  NeumorphicButton(
                    onPressed: () => Navigator.pop(context, _selectedDate),
                    style: const NeumorphicStyle(
                      depth: 4,
                      color: Colors.pinkAccent,
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    child: Text(
                      'picker.ok'.tr(),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NeumorphicTimePickerDialog extends StatefulWidget {
  final TimeOfDay initialTime;

  const _NeumorphicTimePickerDialog({required this.initialTime});

  @override
  State<_NeumorphicTimePickerDialog> createState() =>
      _NeumorphicTimePickerDialogState();
}

class _NeumorphicTimePickerDialogState
    extends State<_NeumorphicTimePickerDialog> {
  late int _selectedHour;
  late int _selectedMinute;

  @override
  void initState() {
    super.initState();
    _selectedHour = widget.initialTime.hour;
    _selectedMinute = widget.initialTime.minute;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: Colors.transparent,
      child: Neumorphic(
        style: NeumorphicStyle(
          depth: 8,
          intensity: 0.65,
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(20)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'picker.pickTime'.tr(),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).textTheme.bodyLarge?.color,
                ),
              ),
              const SizedBox(height: 24),

              // Time display with 3D effect
              FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Neumorphic(
                    style: NeumorphicStyle(
                      depth: -6,
                      intensity: 0.7,
                      color: Theme.of(context).scaffoldBackgroundColor,
                      boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(16)),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24, vertical: 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Hours
                        Column(
                          children: [
                            GestureDetector(
                              onTap: () => setState(() =>
                                  _selectedHour = (_selectedHour + 1) % 24),
                              child: const Icon(Icons.keyboard_arrow_up,
                                  color: Colors.pinkAccent, size: 28),
                            ),
                            Text(
                              _selectedHour.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: 48,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.color,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() => _selectedHour =
                                  (_selectedHour - 1 + 24) % 24),
                              child: const Icon(Icons.keyboard_arrow_down,
                                  color: Colors.pinkAccent, size: 28),
                            ),
                          ],
                        ),
                        Text(
                          ':',
                          style: TextStyle(
                            fontSize: 48,
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).textTheme.bodyLarge?.color,
                          ),
                        ),
                        // Minutes
                        Column(
                          children: [
                            GestureDetector(
                              onTap: () => setState(() {
                                if (_selectedMinute == 59) {
                                  _selectedHour = (_selectedHour + 1) % 24;
                                  _selectedMinute = 0;
                                } else {
                                  _selectedMinute++;
                                }
                              }),
                              child: const Icon(Icons.keyboard_arrow_up,
                                  color: Colors.pinkAccent, size: 28),
                            ),
                            Text(
                              _selectedMinute.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: 48,
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context)
                                    .textTheme
                                    .bodyLarge
                                    ?.color,
                              ),
                            ),
                            GestureDetector(
                              onTap: () => setState(() {
                                if (_selectedMinute == 0) {
                                  _selectedHour = (_selectedHour - 1 + 24) % 24;
                                  _selectedMinute = 59;
                                } else {
                                  _selectedMinute--;
                                }
                              }),
                              child: const Icon(Icons.keyboard_arrow_down,
                                  color: Colors.pinkAccent, size: 28),
                            ),
                          ],
                        ),
                      ],
                    ),
                  )),
              const SizedBox(height: 20),

              Row(children: [
                for (final (label, minutes) in [
                  ('picker.plus1min'.tr(), 1),
                  ('picker.plus5min'.tr(), 5),
                  ('picker.plus30min'.tr(), 30),
                  ('picker.plus1hour'.tr(), 60),
                ])
                  _shortcut(label, () {
                    final time = DateTime.now().add(Duration(minutes: minutes));
                    _selectTime(time.hour, time.minute);
                  }),
              ]),
              Row(children: [
                for (final hour in const [8, 10, 20, 22])
                  _shortcut(
                    "${hour.toString().padLeft(2, '0')}:00",
                    () => _selectTime(hour, 0),
                  ),
              ]),
              const SizedBox(height: 16),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 16,
                overflowAlignment: OverflowBarAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      'picker.cancel'.tr(),
                      style: TextStyle(color: Colors.grey.shade600),
                    ),
                  ),
                  NeumorphicButton(
                    key: const Key('time-picker-confirm'),
                    onPressed: () => Navigator.pop(
                      context,
                      TimeOfDay(hour: _selectedHour, minute: _selectedMinute),
                    ),
                    style: const NeumorphicStyle(
                      depth: 4,
                      color: Colors.pinkAccent,
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    child: Text(
                      'picker.ok'.tr(),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _selectTime(int hour, int minute) {
    setState(() {
      _selectedHour = hour;
      _selectedMinute = minute;
    });
  }

  Widget _shortcut(String label, VoidCallback onTap) => Expanded(
        child: Semantics(
          button: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              child: Neumorphic(
                style: NeumorphicStyle(
                  depth: 3,
                  intensity: 0.6,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShape:
                      NeumorphicBoxShape.roundRect(BorderRadius.circular(8)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(label,
                      style:
                          TextStyle(fontSize: 13, color: Colors.grey.shade700)),
                ),
              ),
            ),
          ),
        ),
      );
}
