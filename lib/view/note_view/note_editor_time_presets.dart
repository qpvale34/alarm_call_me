import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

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
  Widget build(BuildContext context) {
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final accent = Theme.of(context).colorScheme.primary;
    return Neumorphic(
      key: const Key('note_editor_time_presets'),
      style: NeumorphicStyle(
        color: surface,
        depth: 2,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        children: [
          _PresetTile(
            key: const Key('note_editor_morning_preset'),
            icon: Icons.wb_sunny_outlined,
            label: 'quickNote.morningTimeTitle'.tr(),
            time: morningTime,
            selected: morningSelected,
            accent: accent,
            onChanged: _setMorning,
          ),
          const Divider(height: 1),
          _PresetTile(
            key: const Key('note_editor_evening_preset'),
            icon: Icons.nightlight_outlined,
            label: 'quickNote.eveningTimeTitle'.tr(),
            time: eveningTime,
            selected: eveningSelected,
            accent: accent,
            onChanged: _setEvening,
          ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    super.key,
    required this.icon,
    required this.label,
    required this.time,
    required this.selected,
    required this.accent,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final TimeOfDay time;
  final bool selected;
  final Color accent;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
        contentPadding: EdgeInsets.zero,
        secondary: Icon(icon, color: selected ? accent : null),
        title: Text(label),
        subtitle: Text(time.format(context)),
        value: selected,
        onChanged: onChanged,
      );
}
