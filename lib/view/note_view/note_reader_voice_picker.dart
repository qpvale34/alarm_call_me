import 'dart:async';

import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/interactive_note_parser.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class NoteReaderVoicePicker extends StatefulWidget {
  const NoteReaderVoicePicker({
    super.key,
    required this.name,
    required this.locale,
    required this.text,
    required this.onChanged,
  });

  final String? name;
  final String? locale;
  final String Function() text;
  final void Function(String?, String?) onChanged;

  @override
  State<NoteReaderVoicePicker> createState() => _NoteReaderVoicePickerState();
}

class _NoteReaderVoicePickerState extends State<NoteReaderVoicePicker> {
  final _tts = TtsService();
  bool _playing = false;
  int _previewId = 0;
  SystemTtsVoice? _selectedVoice;

  String get _appLanguage =>
      EasyLocalization.of(context)?.locale.languageCode ??
      Localizations.localeOf(context).languageCode;

  Future<List<SystemTtsVoice>> _voices(String appLanguage) async {
    final prefs = await VoiceCustomizationService().load();
    return _tts.getAvailableSystemVoices(
        languageFilter: _tts.resolveTargetLanguage(appLanguage),
        offlineOnly: prefs.offlineSystemVoicesOnly);
  }

  String _voiceLabel(SystemTtsVoice voice) {
    final gender = voice.reportedGender;
    final pitch = voice.reportedPitch;
    final traits = [
      if (gender != null) 'noteReaderVoice.$gender'.tr(),
      if (pitch != null)
        (pitch == 'high'
                ? 'noteReaderVoice.highPitch'
                : 'noteReaderVoice.lowPitch')
            .tr(),
    ];
    return traits.isEmpty
        ? 'noteReaderVoice.variant'.tr(args: [voice.variantName])
        : traits.join(' · ');
  }

  Future<void> _choose() async {
    final voices = _voices(_appLanguage);
    final surface = Theme.of(context).scaffoldBackgroundColor;
    await showDialog<void>(
      context: context,
      builder: (dialog) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Neumorphic(
            style: NeumorphicStyle(
                depth: 6,
                color: surface,
                boxShape:
                    NeumorphicBoxShape.roundRect(BorderRadius.circular(26))),
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Icon(Icons.record_voice_over_outlined,
                    color: Colors.pinkAccent),
                const SizedBox(width: 10),
                Expanded(
                    child: Text('noteReaderVoice.title'.tr(),
                        style: Theme.of(dialog).textTheme.titleMedium)),
                CloseButton(onPressed: () => Navigator.pop(dialog)),
              ]),
              Flexible(
                  child: FutureBuilder<List<SystemTtsVoice>>(
                future: voices,
                builder: (context, snapshot) {
                  final items = snapshot.data ?? const <SystemTtsVoice>[];
                  return ListView.builder(
                      shrinkWrap: true,
                      itemCount: 1 + (items.isEmpty ? 1 : items.length),
                      itemBuilder: (context, index) {
                        if (index == 1 && items.isEmpty) {
                          return Padding(
                              padding: const EdgeInsets.all(12),
                              child: snapshot.connectionState ==
                                      ConnectionState.done
                                  ? Text('noteReaderVoice.noVoices'.tr())
                                  : const LinearProgressIndicator());
                        }
                        final voice = index == 0 ? null : items[index - 1];
                        final selected = widget.name == voice?.name &&
                            widget.locale == voice?.locale;
                        return ListTile(
                          selected: selected,
                          selectedColor: Colors.pinkAccent,
                          title: Text(voice == null
                              ? 'noteReaderVoice.systemDefault'.tr()
                              : _voiceLabel(voice)),
                          subtitle: voice == null
                              ? null
                              : Text([
                                  voice.name,
                                  voice.locale,
                                  (voice.isOffline
                                          ? 'noteReaderVoice.offline'
                                          : 'noteReaderVoice.online')
                                      .tr(),
                                ].join(' · ')),
                          trailing:
                              selected ? const Icon(Icons.check_rounded) : null,
                          onTap: () {
                            _selectedVoice = voice;
                            widget.onChanged(voice?.name, voice?.locale);
                            Navigator.pop(dialog);
                          },
                        );
                      });
                },
              )),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _preview() async {
    final id = ++_previewId;
    if (_playing) {
      await _tts.stopPreview();
      if (mounted && id == _previewId) setState(() => _playing = false);
      return;
    }
    final text = InteractiveNoteParser.toSpokenText(widget.text()).trim();
    if (text.isEmpty) return;
    final appLanguage = _appLanguage;
    setState(() => _playing = true);
    final name = widget.name;
    final locale = widget.locale;
    await VoiceCustomizationService().load();
    if (!mounted || id != _previewId) return;
    final success = await _tts.previewSystemVoice(text,
        languageCode: _tts.resolveTargetLanguage(appLanguage),
        voice: name != null && locale != null
            ? SystemTtsVoice(name: name, locale: locale, isOffline: false)
            : null);
    if (!mounted || id != _previewId) return;
    setState(() => _playing = false);
    if (!success) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('noteReaderVoice.previewError'.tr())));
    }
  }

  @override
  void dispose() {
    if (_playing) unawaited(_tts.stopPreview());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: NeumorphicToolButton(
              key: const Key('editor-reader-voice'),
              icon: Icons.record_voice_over_outlined,
              label: 'noteReaderVoice.title'.tr(),
              detail: widget.name == null
                  ? 'noteReaderVoice.systemDefault'.tr()
                  : _selectionLabel(),
              selected: widget.name != null,
              onPressed: _playing ? null : _choose,
            ),
          ),
          Expanded(
            child: NeumorphicToolButton(
              key: const Key('editor-reader-preview'),
              label: (_playing
                      ? 'noteReaderVoice.stop'
                      : 'noteReaderVoice.preview')
                  .tr(),
              icon: _playing
                  ? Icons.stop_circle_outlined
                  : Icons.play_circle_outline,
              selected: _playing,
              onPressed: _preview,
            ),
          ),
        ],
      );

  String _selectionLabel() {
    final selected = _selectedVoice;
    final voice =
        selected?.name == widget.name && selected?.locale == widget.locale
            ? selected
            : null;
    // A saved note stores the engine identifier and locale for playback.
    // Reuse them without waking the speech engine just to display the editor.
    final label = _voiceLabel(voice ??
        SystemTtsVoice(
          name: widget.name!,
          locale: widget.locale ?? '',
          isOffline: false,
        ));
    return [label, if (widget.locale != null) widget.locale!].join(' · ');
  }
}
