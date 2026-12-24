import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../model/note_model.dart';
import '../../services/note_share_service.dart';
import '../common_widget/neumorphic_controls.dart';

enum _Screen { note, event, apps, recipient, message }

/// Rehearse the system screens without opening the calendar or share sheet.
class NoteActionPractice extends StatefulWidget {
  const NoteActionPractice({
    super.key,
    required this.calendar,
    required this.onComplete,
  });

  final bool calendar;
  final VoidCallback onComplete;

  @override
  State<NoteActionPractice> createState() => _NoteActionPracticeState();
}

class _NoteActionPracticeState extends State<NoteActionPractice> {
  _Screen _screen = _Screen.note;
  late final DateTime _today = DateTime.now();
  late final DateTime _start =
      DateTime(_today.year, _today.month, _today.day + 1, 9);

  void _show(_Screen screen) => setState(() => _screen = screen);

  String _message() {
    final sample = NoteModel(
      id: 'tutorial',
      title: 'tutorial.sample2'.tr(),
      textContent: 'tutorial.sentence'.tr(),
      links: ['tutorial.url'.tr()],
      contactId: 'assistant',
      contactName: 'contact.assistant'.tr(),
      alarmTime: _start,
      alarmId: 0,
    );
    return NoteShareService().formatShareText(
      sample,
      localeTag: context.locale.languageCode,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final calendar = widget.calendar;
    final instruction = switch (_screen) {
      _Screen.note => calendar ? 'openCalendar' : 'openShare',
      _Screen.event => 'reviewEvent',
      _Screen.apps => 'chooseApp',
      _Screen.recipient => 'chooseRecipient',
      _Screen.message => 'reviewMessage',
    };
    final isNote = _screen == _Screen.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text('tutorial.actions.$instruction'.tr()),
        ),
        const SizedBox(height: 16),
        if (isNote || _screen == _Screen.event) ...[
          Text((isNote ? 'note.active' : 'tutorial.actions.event').tr(),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              )),
          const SizedBox(height: 8),
          Text('tutorial.sample2'.tr(), style: theme.textTheme.titleMedium),
          Text('tutorial.sentence'.tr()),
          if (!calendar) Text('tutorial.url'.tr()),
          const SizedBox(height: 8),
          Text(isNote
              ? 'tutorial.tomorrow'.tr()
              : 'tutorial.actions.eventTime'.tr()),
          const Divider(height: 28),
        ],
        if (isNote)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: NeumorphicIconButton(
              buttonKey:
                  Key(calendar ? 'practice_calendar' : 'practice_share_note'),
              icon: calendar ? Icons.edit_calendar : Icons.share_rounded,
              iconColor: calendar ? theme.colorScheme.primary : Colors.teal,
              tooltip: (calendar ? 'call.addToCalendar' : 'share.button').tr(),
              size: 24,
              iconSize: 22,
              padding: const EdgeInsets.all(12),
              onPressed: () => _show(calendar ? _Screen.event : _Screen.apps),
            ),
          ),
        if (_screen == _Screen.event)
          FilledButton.icon(
            key: const Key('practice_calendar_save'),
            onPressed: widget.onComplete,
            icon: const Icon(Icons.check),
            label: Text('alarm.save'.tr()),
          ),
        if (_screen == _Screen.apps)
          FilledButton.tonalIcon(
            key: const Key('practice_share_messages'),
            onPressed: () => _show(_Screen.recipient),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: Text('tutorial.actions.messages'.tr()),
          ),
        if (_screen == _Screen.recipient)
          FilledButton.tonalIcon(
            key: const Key('practice_share_recipient'),
            onPressed: () => _show(_Screen.message),
            icon: const Icon(Icons.person_outline_rounded),
            label: Text('tutorial.actions.recipient'.tr()),
          ),
        if (_screen == _Screen.message) ...[
          Text('tutorial.actions.recipient'.tr(),
              style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(_message()),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const Key('practice_share_send'),
            onPressed: widget.onComplete,
            icon: const Icon(Icons.send_rounded),
            label: Text('tutorial.actions.send'.tr()),
          ),
        ],
        if (!isNote)
          TextButton(
            key: const Key('practice_action_cancel'),
            onPressed: () => _show(_Screen.note),
            child: Text('alarm.cancel'.tr()),
          ),
      ],
    );
  }
}
