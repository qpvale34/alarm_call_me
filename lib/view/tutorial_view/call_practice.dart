import 'dart:async';

import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

enum _Call { incoming, declined, active, snooze }

/// A preview only. Never starts an alarm or reads the user's own notes.
class CallPractice extends StatefulWidget {
  const CallPractice({super.key, required this.onComplete, this.speech});

  final VoidCallback onComplete;
  final TtsService? speech;

  @override
  State<CallPractice> createState() => _CallPracticeState();
}

class _CallPracticeState extends State<CallPractice>
    with WidgetsBindingObserver {
  late final _speech = widget.speech ?? TtsService();
  _Call _call = _Call.incoming;
  bool _attached = true;
  bool _paused = false;
  bool _speaking = false;
  bool _unavailable = false;
  int _line = 0;
  int _run = 0;

  List<String> get _script => [
        'tutorial.sample'.tr(),
        'call.checkingVoiceNotes'.tr(),
        if (_attached) ...[
          'call.playingVoiceNotes'.tr(),
          'tutorial.demoClip'.tr(),
        ] else
          'call.noVoiceNotes'.tr(),
      ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.isCurrentOf(context) == false && _speaking) {
      _pause();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _speaking) _pause();
  }

  void _stop() {
    _run++;
    if (_speaking) unawaited(_speech.stopPreview());
    _speaking = false;
  }

  void _pause() {
    _stop();
    setState(() => _paused = true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  Future<void> _play({bool resume = false}) async {
    final run = ++_run;
    final language = context.locale.languageCode;
    final script = _script;
    setState(() {
      _call = _Call.active;
      if (!resume) _line = 0;
      _paused = false;
      _speaking = true;
      _unavailable = false;
    });
    while (_line < script.length) {
      final ok = await _speech.previewSystemVoice(script[_line],
          languageCode: language);
      if (!mounted || run != _run) return;
      if (!ok) {
        setState(() {
          _speaking = false;
          _unavailable = true;
        });
        return;
      }
      setState(() => _line++);
    }
    setState(() => _speaking = false);
  }

  void _finish() {
    _stop();
    widget.onComplete();
  }

  Widget _phoneButton(String key, IconData icon, String label, Color color,
          VoidCallback action) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        IconButton.filled(
          key: Key('practice_$key'),
          iconSize: 28,
          style: IconButton.styleFrom(
              backgroundColor: color, foregroundColor: Colors.white),
          onPressed: action,
          icon: Icon(icon),
          tooltip: label.tr(),
        ),
        Text(label.tr()),
      ]);

  Widget _incoming() => Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xff415e6b), Color(0xff18252d)],
          ),
        ),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: DefaultTextStyle(
          style: const TextStyle(color: Colors.white, fontSize: 14),
          child: Column(children: [
            Text('call.incoming'.tr()),
            const SizedBox(height: 8),
            const CircleAvatar(
                radius: 36,
                backgroundImage: AssetImage('assets/images/asistant.webp')),
            const SizedBox(height: 8),
            Text('contact.assistant'.tr(),
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const SizedBox(height: 18),
            Wrap(
                alignment: WrapAlignment.center,
                spacing: 30,
                runSpacing: 10,
                children: [
                  _phoneButton(
                      'decline',
                      Icons.call_end,
                      'call.decline',
                      Colors.red.shade700,
                      () => setState(() => _call = _Call.declined)),
                  _phoneButton('answer', Icons.call, 'call.answer',
                      Colors.green.shade700, _play),
                ]),
          ]),
        ),
      );

  Widget _active() {
    final script = _script;
    final colors = Theme.of(context).colorScheme;
    return Column(children: [
      for (var i = 0; i < script.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Icon(
                i == 0
                    ? Icons.notes
                    : i == 1
                        ? Icons.search
                        : Icons.graphic_eq,
                color: _line == i ? colors.primary : colors.outline,
                size: 20),
            const SizedBox(width: 8),
            Expanded(
                child: Text(script[i],
                    style: TextStyle(
                        fontWeight:
                            _line == i ? FontWeight.bold : FontWeight.normal))),
          ]),
        ),
      if (_unavailable)
        Text('tutorial.textOnly'.tr(),
            style: Theme.of(context).textTheme.bodySmall),
      const Divider(),
      Wrap(alignment: WrapAlignment.center, children: [
        TextButton.icon(
            key: const Key('practice_replay'),
            onPressed: () {
              _stop();
              _play();
            },
            icon: const Icon(Icons.replay),
            label: Text('call.repeat'.tr())),
        if (_speaking || _paused)
          TextButton.icon(
              key: const Key('practice_pause'),
              onPressed: _paused ? () => _play(resume: true) : _pause,
              icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
              label: Text((_paused ? 'call.resume' : 'call.pause').tr())),
      ]),
      Wrap(
          alignment: WrapAlignment.center,
          spacing: 24,
          runSpacing: 8,
          children: [
            _phoneButton('snooze', Icons.keyboard_double_arrow_up,
                'call.snooze', Colors.blueGrey, () {
              _stop();
              setState(() => _call = _Call.snooze);
            }),
            _phoneButton('end', Icons.call_end, 'call.finish',
                Colors.red.shade700, _finish),
          ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => switch (_call) {
        _Call.incoming => Column(children: [
            _incoming(),
            SwitchListTile(
              key: const Key('practice_voice_toggle'),
              contentPadding: EdgeInsets.zero,
              title: Text('call.voicePlay'.tr()),
              value: _attached,
              onChanged: (value) => setState(() => _attached = value),
            ),
          ]),
        _Call.declined => Column(children: [
            Text('tutorial.declined'.tr()),
            TextButton.icon(
                key: const Key('practice_retry'),
                onPressed: () => setState(() => _call = _Call.incoming),
                icon: const Icon(Icons.replay),
                label: Text('call.repeat'.tr())),
          ]),
        _Call.active => _active(),
        _Call.snooze => Column(children: [
            Text('tutorial.snoozeHint'.tr()),
            Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
              for (final minutes
                  in VoiceCustomizationService().current.snoozePresets)
                ActionChip(
                  key: Key('practice_snooze_$minutes'),
                  label: Text('$minutes ${'call.minutes'.tr()}'),
                  onPressed: _finish,
                ),
            ]),
          ]),
      };
}
