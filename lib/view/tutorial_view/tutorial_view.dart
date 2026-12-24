import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'attachment_preview_practice.dart';
import 'call_practice.dart';
import 'editor_practice.dart';
import 'note_action_practice.dart';
import 'note_practice.dart';
import 'widget_practice.dart';

enum _Step {
  create,
  tools,
  extras,
  schedule,
  attach,
  incoming,
  delete,
  selection,
  link,
  images,
  hold,
  picker,
  grid,
  quick,
  voice,
  previews,
  calendar,
  shareNote
}

class TutorialView extends StatefulWidget {
  const TutorialView({super.key});

  @override
  State<TutorialView> createState() => _TutorialViewState();
}

class _TutorialViewState extends State<TutorialView> {
  static const _progress = 'tutorial_step_v3';
  SharedPreferences? _prefs;
  int _index = 0;
  bool _completed = false;
  bool _quickOpen = false;
  String? _sample;

  @override
  void initState() {
    super.initState();
    _resume();
  }

  Future<void> _resume() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _prefs = prefs;
      _index = (prefs.getInt(_progress) ?? _legacyStep(prefs))
          .clamp(0, _Step.values.length);
    });
  }

  // Keep unfinished lessons in place. Returning graduates start at the new material.
  int _legacyStep(SharedPreferences prefs) {
    final previous = prefs.getInt('tutorial_step_v2') ?? 0;
    if (previous == 10) return _Step.tools.index;
    if (previous <= 0 || previous > 10) return 0;
    return _Step.delete.index + previous - 1;
  }

  void _go(int index) {
    FocusScope.of(context).unfocus();
    setState(() {
      _index = index;
      _completed = false;
      _quickOpen = false;
      if (index == 0) _sample = null;
    });
    if (_prefs!.getInt(_progress) != index) {
      _prefs!.setInt(_progress, index);
    }
  }

  void _complete() {
    FocusScope.of(context).unfocus();
    setState(() => _completed = true);
    _prefs!.setInt(_progress, _index + 1);
  }

  Widget _practice(_Step step) {
    switch (step) {
      case _Step.tools:
      case _Step.extras:
      case _Step.schedule:
      case _Step.attach:
        return EditorPractice(
          stage: EditorStage.values.byName(step.name),
          onComplete: _complete,
        );
      case _Step.incoming:
        return CallPractice(onComplete: _complete);
      case _Step.previews:
        return AttachmentPreviewPractice(onComplete: _complete);
      case _Step.calendar:
      case _Step.shareNote:
        return NoteActionPractice(
          calendar: step == _Step.calendar,
          onComplete: _complete,
        );
      case _Step.hold:
      case _Step.picker:
      case _Step.grid:
      case _Step.voice:
      case _Step.quick when !_quickOpen:
        return WidgetPractice(
          stage: WidgetStage.values.byName(step.name),
          onComplete: step == _Step.quick
              ? () => setState(() => _quickOpen = true)
              : _complete,
        );
      default:
        return NotePractice(
          task: NoteTask.values.byName(step.name),
          sample: _sample ?? 'tutorial.sample'.tr(),
          onComplete: (text) {
            if (step == _Step.create) _sample = text;
            _complete();
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _Step.values.length;
    final done = _index == count;
    final step = done ? null : _Step.values[_index];
    final theme = Theme.of(context);
    final title = 'tutorial.settingsTitle'.tr();
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            key: const Key('tutorial_skip'),
            onPressed: () => Navigator.of(context).maybePop(),
            child: Text((done ? 'tutorial.close' : 'tutorial.skip').tr()),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Text(
          'tutorial.resumeHint'.tr(namedArgs: {'title': title}),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall,
        ),
      ),
      body: _prefs == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: ListView(
                    key: ValueKey((_index, _completed, _quickOpen)),
                    padding: const EdgeInsets.all(20),
                    children: [
                      Row(children: [
                        if (_index > 0 && !done)
                          IconButton(
                            key: const Key('tutorial_back'),
                            tooltip: 'tutorial.back'.tr(),
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => _go(_index - 1),
                          ),
                        Expanded(
                            child: LinearProgressIndicator(
                          value: (_index + (_completed ? 1 : 0)) / count,
                          color: Colors.teal,
                          minHeight: 8,
                          borderRadius: BorderRadius.circular(8),
                        )),
                        const SizedBox(width: 12),
                        Text('${done ? count : _index + 1} / $count'),
                      ]),
                      const SizedBox(height: 20),
                      if (step != null && !_completed) ...[
                        Text('tutorial.${_quickOpen ? 'time' : step.name}'.tr(),
                            style: theme.textTheme.titleLarge
                                ?.copyWith(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 10),
                        Text(
                            (switch (step) {
                              _Step.incoming => 'tutorial.audioHint',
                              _Step.calendar => 'tutorial.actions.calendarHint',
                              _Step.shareNote => 'tutorial.actions.shareHint',
                              _ => 'tutorial.practice',
                            })
                                .tr(),
                            style: theme.textTheme.bodySmall),
                        const SizedBox(height: 20),
                        Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(24)),
                          margin: EdgeInsets.zero,
                          child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: _practice(step)),
                        ),
                      ] else ...[
                        const SizedBox(height: 32),
                        Icon(
                            done
                                ? Icons.emoji_events_rounded
                                : Icons.check_circle_rounded,
                            size: 68,
                            color: done ? Colors.amber.shade700 : Colors.teal),
                        const SizedBox(height: 16),
                        Text(
                            step == null
                                ? 'tutorial.finished'.tr()
                                : 'tutorial.result.${step.name}'.tr(),
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleLarge),
                        const SizedBox(height: 24),
                        FilledButton.icon(
                          key: Key(done ? 'tutorial_restart' : 'tutorial_next'),
                          onPressed: () => _go(done ? 0 : _index + 1),
                          icon: Icon(done
                              ? Icons.replay_rounded
                              : Icons.arrow_forward_rounded),
                          label: Text((done
                                  ? 'tutorial.restart'
                                  : _index == count - 1
                                      ? 'tutorial.finish'
                                      : 'tutorial.next')
                              .tr()),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
