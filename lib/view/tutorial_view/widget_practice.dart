import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

enum WidgetStage { hold, picker, grid, quick, voice }

enum _Voice { closed, ready, recording, stopped }

class WidgetPractice extends StatefulWidget {
  const WidgetPractice(
      {super.key, required this.stage, required this.onComplete});
  final WidgetStage stage;
  final VoidCallback onComplete;

  @override
  State<WidgetPractice> createState() => _WidgetPracticeState();
}

class _WidgetPracticeState extends State<WidgetPractice> {
  bool _menu = false;
  _Voice _voice = _Voice.closed;
  String? _openNote;

  @override
  Widget build(BuildContext context) {
    switch (widget.stage) {
      case WidgetStage.hold:
        return GestureDetector(
          key: const Key('practice_home'),
          onLongPress: () => setState(() => _menu = true),
          child: Container(
            height: 228,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xff224c6e), Color(0xff7ccabd)]),
            ),
            alignment: Alignment.bottomCenter,
            padding: const EdgeInsets.all(12),
            child: _menu
                ? FilledButton.icon(
                    key: const Key('practice_widgets'),
                    onPressed: widget.onComplete,
                    icon: const Icon(Icons.widgets_rounded),
                    label: Text('tutorial.widgets'.tr()))
                : const Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                        CircleAvatar(child: Icon(Icons.phone)),
                        CircleAvatar(child: Icon(Icons.chat_bubble)),
                        CircleAvatar(child: Icon(Icons.camera_alt))
                      ]),
          ),
        );
      case WidgetStage.picker:
        final folder = context.locale.languageCode == 'tr'
            ? 'drawable-tr-nodpi'
            : 'drawable-nodpi';
        return InkWell(
          key: const Key('practice_main'),
          onTap: widget.onComplete,
          child: Column(children: [
            Image.asset(
              'android/app/src/main/res/$folder/widget_preview_image.png',
              height: 192,
              cacheWidth: 600,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
            ),
            const SizedBox(height: 8),
            Text('tutorial.mainWidget'.tr(), textAlign: TextAlign.center),
          ]),
        );
      case WidgetStage.grid:
        if (_openNote != null) {
          return Column(children: [
            Text(_openNote!, style: Theme.of(context).textTheme.titleLarge),
            TextButton.icon(
              key: const Key('practice_close_card'),
              icon: const Icon(Icons.arrow_back),
              label: Text('tutorial.widgets'.tr()),
              onPressed: () => setState(() => _openNote = null),
            ),
          ]);
        }
        return _NoteGrid(
            onAdd: widget.onComplete,
            onOpen: (note) => setState(() => _openNote = note));
      case WidgetStage.quick:
      case WidgetStage.voice:
        final voice = widget.stage == WidgetStage.voice;
        if (voice && _voice != _Voice.closed) return _recorder();
        final code = context.locale.languageCode;
        final file =
            voice ? 'quick_voice_art_$code.webp' : 'quick_note_art_$code.png';
        return Center(
            child: InkWell(
          key: Key(voice ? 'practice_voice' : 'practice_quick'),
          onTap: voice
              ? () => setState(() => _voice = _Voice.ready)
              : widget.onComplete,
          child: Image.asset(
            'android/app/src/main/res/drawable-nodpi/$file',
            width: 144,
            height: 144,
            cacheWidth: 360,
            fit: BoxFit.contain,
            semanticLabel:
                (voice ? 'quickVoice.title' : 'quickNote.title').tr(),
          ),
        ));
    }
  }

  Widget _recorder() {
    final recording = _voice == _Voice.recording;
    return Column(children: [
      Text('quickVoice.title'.tr(),
          style: Theme.of(context).textTheme.titleMedium),
      Text('tutorial.micHint'.tr(), textAlign: TextAlign.center),
      const SizedBox(height: 16),
      if (_voice == _Voice.stopped)
        FilledButton.icon(
          key: const Key('practice_voice_save'),
          onPressed: widget.onComplete,
          icon: const Icon(Icons.check),
          label: Text('quickVoice.save'.tr()),
        )
      else ...[
        IconButton.filled(
          key: Key(recording ? 'practice_stop' : 'practice_mic'),
          onPressed: () => setState(
              () => _voice = recording ? _Voice.stopped : _Voice.recording),
          style: IconButton.styleFrom(backgroundColor: Colors.pinkAccent),
          icon: Icon(recording ? Icons.stop_rounded : Icons.mic_rounded,
              size: 38),
        ),
        Text((recording ? 'quickVoice.stop' : 'quickVoice.tapToRecord').tr(),
            textAlign: TextAlign.center),
      ],
    ]);
  }
}

/// Mirrors widget_scroll_grid.xml, including bottom padding for the add button.
class _NoteGrid extends StatelessWidget {
  const _NoteGrid({required this.onAdd, required this.onOpen});
  final VoidCallback onAdd;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final notes = [
      'tutorial.sample'.tr(),
      'tutorial.sample2'.tr(),
      'tutorial.sample3'.tr(),
      'tutorial.sample4'.tr(),
      'tutorial.sentence'.tr(),
      'tutorial.timedNote'.tr(),
    ];
    return Container(
      height: 256,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xfffffce0), Color(0xffe3b861), Color(0xff8a5e25)]),
        border: Border.all(color: const Color(0xff8a5e25)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Stack(children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xfff2e2ba),
            borderRadius: BorderRadius.circular(10),
          ),
          child: GridView.builder(
            primary: false,
            padding: const EdgeInsets.only(bottom: 54),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 6,
              crossAxisSpacing: 5,
              mainAxisExtent: 94,
            ),
            itemCount: notes.length,
            itemBuilder: (context, i) => Material(
              color: const Color(0xfffffcf5),
              elevation: 1,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: Key('practice_card_$i'),
                onTap: () => onOpen(notes[i]),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                            child: Text(notes[i],
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                                style: const TextStyle(
                                    color: Color(0xff5c4738),
                                    fontWeight: FontWeight.bold))),
                        FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(children: [
                              if (i == 0)
                                const Icon(Icons.push_pin_rounded,
                                    size: 14, color: Colors.pinkAccent),
                              const SizedBox(width: 4),
                              Text(
                                  TimeOfDay(hour: 9 + i, minute: 0)
                                      .format(context),
                                  style: const TextStyle(
                                      color: Color(0xff926019), fontSize: 12)),
                              const SizedBox(width: 8),
                              Icon(i.isEven ? Icons.phone : Icons.notifications,
                                  size: 16, color: Colors.pinkAccent),
                            ])),
                      ]),
                ),
              ),
            ),
          ),
        ),
        Positioned(
            right: 4,
            bottom: 4,
            child: IconButton.filled(
              key: const Key('practice_add'),
              tooltip: 'tutorial.addNote'.tr(),
              style: IconButton.styleFrom(
                  backgroundColor: const Color(0xffff3168)),
              icon: const Icon(Icons.add, size: 30),
              onPressed: onAdd,
            )),
      ]),
    );
  }
}
