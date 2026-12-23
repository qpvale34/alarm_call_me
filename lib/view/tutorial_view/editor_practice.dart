import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

enum EditorStage { tools, extras, schedule, attach }

class EditorPractice extends StatefulWidget {
  const EditorPractice({
    super.key,
    required this.stage,
    required this.onComplete,
  });

  final EditorStage stage;
  final VoidCallback onComplete;

  @override
  State<EditorPractice> createState() => _EditorPracticeState();
}

class _EditorPracticeState extends State<EditorPractice> {
  int _step = 0;
  bool _call = false;
  bool _pinned = false;
  String? _detail;

  void _advance(int step) => setState(() => _step = step);

  Widget _button(String key, String label, IconData icon, VoidCallback? action,
          {bool selected = false}) =>
      OutlinedButton.icon(
        key: Key('practice_$key'),
        onPressed: action,
        icon: Icon(icon, size: 18),
        label: Text(label.tr(), textAlign: TextAlign.center),
        style: selected
            ? OutlinedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer)
            : null,
      );

  Widget _tools() => Column(mainAxisSize: MainAxisSize.min, children: [
        if (_step == 0)
          _button('dictate', 'quickNote.dictate', Icons.mic_none_rounded,
              () => _advance(1))
        else ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(14)),
            child:
                Text('tutorial.sample'.tr(), key: const Key('practice_text')),
          ),
          const SizedBox(height: 8),
          if (_step == 1)
            _button('tools', 'noteInteractive.toolsPopupTitle',
                Icons.tune_rounded, () => _advance(2))
          else ...[
            if (_step == 2)
              _button('checklist', 'noteInteractive.toolbarChecklist',
                  Icons.check_box_outlined, () => _advance(3)),
            if (_step >= 3)
              CheckboxListTile(
                key: const Key('practice_check'),
                contentPadding: EdgeInsets.zero,
                title: Text('tutorial.sample'.tr()),
                value: false,
                onChanged: (_) => widget.onComplete(),
              ),
          ],
        ],
      ]);

  Widget _extras() {
    const options = [
      ('caller', 'note.callerName', Icons.account_circle_outlined),
      ('color', 'noteInteractive.toolbarColor', Icons.palette_outlined),
      ('ringtone', 'note.ringtone', Icons.music_note_rounded),
      (
        'reader',
        'settingsHub.readerVoiceTitle',
        Icons.record_voice_over_rounded
      ),
      ('image', 'note.image', Icons.add_photo_alternate_outlined),
      ('video', 'note.video', Icons.videocam_outlined),
      ('link', 'note.addLink', Icons.add_link),
      ('pin', 'note.pinToTop', Icons.push_pin_outlined),
    ];
    return Column(children: [
      Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
        for (final (id, label, icon) in options)
          _button(id, label, id == 'pin' && _pinned ? Icons.push_pin : icon,
              () {
            setState(() {
              if (id == 'pin') _pinned = !_pinned;
              _detail = id == 'pin' && !_pinned ? null : id;
            });
          }, selected: id == 'pin' ? _pinned : id == _detail),
      ]),
      if (_detail != null)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text('tutorial.controls.$_detail'.tr(),
              textAlign: TextAlign.center),
        ),
      if (_pinned)
        _button('extras_done', 'note.ok', Icons.check, widget.onComplete),
    ]);
  }

  Widget _schedule() => Column(mainAxisSize: MainAxisSize.min, children: [
        _button('alarm', 'note.alarmTime', Icons.alarm_rounded,
            _step == 0 ? () => _advance(1) : null,
            selected: _step >= 1),
        if (_step == 1)
          _button('hour', 'tutorial.hour', Icons.schedule_rounded,
              () => _advance(2)),
        if (_step >= 2)
          Text('tutorial.hour'.tr(),
              style: Theme.of(context).textTheme.titleLarge),
        if (_step >= 2)
          _button('repeat', 'note.repeat', Icons.repeat_rounded,
              _step == 2 ? () => _advance(3) : null,
              selected: _step >= 3),
        if (_step >= 3)
          _button('daily', 'note.repeatDaily', Icons.today_rounded,
              _step == 3 ? () => _advance(4) : null,
              selected: _step >= 4),
        if (_step >= 4 && !_call)
          Text('tutorial.toggleCall'.tr(), textAlign: TextAlign.center),
        if (_step >= 4)
          _button(
              'delivery',
              _call ? 'note.deliveryCall' : 'note.deliveryNotification',
              _call ? Icons.call_rounded : Icons.notifications_active_outlined,
              () => setState(() => _call = !_call),
              selected: _call),
        if (_call)
          _button('schedule_save', 'note.save', Icons.check_rounded,
              widget.onComplete),
      ]);

  Widget _attach() => Column(mainAxisSize: MainAxisSize.min, children: [
        _button('attach', 'note.addVoiceNote', Icons.mic_rounded,
            _step == 0 ? () => _advance(1) : null,
            selected: _step >= 1),
        if (_step >= 1)
          _button('record_source', 'note.recordAudioSource',
              Icons.graphic_eq_rounded, _step == 1 ? () => _advance(2) : null,
              selected: _step == 2),
        if (_step == 2) Text('tutorial.mockRecording'.tr()),
        if (_step == 2)
          _button('record_stop', 'note.recordStop', Icons.stop_circle_outlined,
              () => _advance(3)),
        if (_step >= 3) Text('tutorial.attached'.tr()),
        if (_step >= 3)
          _button('attach_save', 'note.save', Icons.check_rounded,
              widget.onComplete),
      ]);

  @override
  Widget build(BuildContext context) => switch (widget.stage) {
        EditorStage.tools => _tools(),
        EditorStage.extras => _extras(),
        EditorStage.schedule => _schedule(),
        EditorStage.attach => _attach(),
      };
}
