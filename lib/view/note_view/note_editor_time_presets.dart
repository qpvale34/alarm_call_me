import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';

/// Two mutually exclusive quick reminder time choices shown below the alarm.
class NoteEditorTimePresets extends StatelessWidget {
  const NoteEditorTimePresets({
    super.key,
    this.morningTime = QuickNotePreferences.morningInitialTime,
    this.eveningTime = QuickNotePreferences.eveningInitialTime,
    required this.morningSelected,
    required this.eveningSelected,
    required this.onMorningChanged,
    required this.onEveningChanged,
  });

  final TimeOfDay morningTime;
  final TimeOfDay eveningTime;
  final bool morningSelected;
  final bool eveningSelected;
  final ValueChanged<bool> onMorningChanged;
  final ValueChanged<bool> onEveningChanged;

  void _setMorning(bool value) {
    onMorningChanged(value);
    if (value && eveningSelected) onEveningChanged(false);
  }

  void _setEvening(bool value) {
    onEveningChanged(value);
    if (value && morningSelected) onMorningChanged(false);
  }

  @override
  Widget build(BuildContext context) => Row(
        key: const Key('note_editor_time_presets'),
        children: [
          Expanded(
            child: NeumorphicToolButton(
              key: const Key('note_editor_morning_preset'),
              icon: morningSelected
                  ? Icons.wb_sunny_rounded
                  : Icons.wb_sunny_outlined,
              label: 'quickNote.morningTimeTitle'.tr(),
              detail: morningTime.format(context),
              selected: morningSelected,
              onPressed: () => _setMorning(!morningSelected),
            ),
          ),
          Expanded(
            child: NeumorphicToolButton(
              key: const Key('note_editor_evening_preset'),
              icon: eveningSelected
                  ? Icons.nightlight_rounded
                  : Icons.nightlight_outlined,
              label: 'quickNote.eveningTimeTitle'.tr(),
              detail: eveningTime.format(context),
              selected: eveningSelected,
              onPressed: () => _setEvening(!eveningSelected),
            ),
          ),
        ],
      );
}
