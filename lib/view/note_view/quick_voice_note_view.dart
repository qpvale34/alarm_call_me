import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/audio_record_service.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/support_dialog.dart';
import 'package:clock_analog/services/quick_voice_preferences.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/view/note_view/alarm_conflict_notice.dart';
import 'package:clock_analog/view/note_view/note_delivery_switch.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class QuickVoiceNoteView extends StatefulWidget {
  const QuickVoiceNoteView({super.key, this.premiumService, this.recorder});
  final PremiumService? premiumService;
  final AudioRecordService? recorder;
  @override
  State<QuickVoiceNoteView> createState() => _QuickVoiceNoteViewState();
}

class _QuickVoiceNoteViewState extends State<QuickVoiceNoteView>
    with WidgetsBindingObserver {
  late final _recorder = widget.recorder ?? AudioRecordService();
  final _player = AudioPlayer();
  final _paths = <String>[];
  StreamSubscription<void>? _complete;
  TimeOfDay _time = QuickVoicePreferences.initialTime;
  NoteDeliveryMode _delivery = NoteDeliveryMode.call;
  bool _recording = false,
      _saving = false,
      _busy = false,
      _paused = false,
      _loaded = false;
  int? _playing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    QuickVoicePreferences.load().then((value) {
      if (mounted) {
        setState(() {
          _time = value;
          _loaded = true;
        });
      }
    });
    _complete = _player.onPlayerComplete.listen((_) => _resetPlayer());
  }

  void _resetPlayer() {
    if (mounted) {
      setState(() {
        _playing = null;
        _paused = false;
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      if (_recording && !_busy) unawaited(_toggleRecord());
      if (_playing != null) unawaited(_stop());
    }
  }

  Future<void> _stop() async {
    if (_playing != null) await _player.stop();
    _resetPlayer();
  }

  Future<void> _toggleRecord() async {
    if (_busy || _saving) return;
    setState(() => _busy = true);
    try {
      if (_recording) {
        final path = await _recorder.stopRecording();
        if (path == null) {
          _message('quickVoice.saveError');
        } else if (!mounted) {
          await _discard(path);
        } else {
          _paths.add(path);
        }
        _recording = false;
      } else {
        await _stop();
        if (!mounted) return;
        final started = await _recorder.startRecording();
        if (!mounted) {
          if (started) await _recorder.cancelRecording();
          return;
        }
        _recording = started;
        if (!started) _message('quickVoice.permissionError');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _play(int index) async {
    if (_busy || _recording || _saving) return;
    setState(() => _busy = true);
    try {
      if (_playing == index) {
        if (_paused) {
          await _player.resume();
        } else {
          await _player.pause();
        }
        _paused = !_paused;
      } else {
        await _stop();
        if (!mounted) return;
        _playing = index;
        await _player.play(DeviceFileSource(_paths[index]));
      }
    } catch (_) {
      _resetPlayer();
      _message('quickVoice.playError');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _discard(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {/* Already removed. */}
  }

  Future<void> _delete(int index) async {
    if (_busy || _saving || _recording) return;
    setState(() => _busy = true);
    try {
      await _stop();
      if (mounted) await _discard(_paths.removeAt(index));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  DateTime _nextAlarmTime() {
    final now = DateTime.now();
    var time = DateTime(now.year, now.month, now.day, _time.hour, _time.minute);
    if (!time.isAfter(now)) {
      time =
          DateTime(now.year, now.month, now.day + 1, _time.hour, _time.minute);
    }
    return time;
  }

  Future<void> _save() async {
    if (!_loaded || _busy || _saving || _recording || _paths.isEmpty) return;
    setState(() => _saving = true);
    try {
      await _stop();
      if (!mounted) return;
      final service = widget.premiumService ?? PremiumService.instance;
      final choice = await chooseSupport(context, service);
      if (!mounted || choice == null) return;
      final time = _nextAlarmTime();
      final note = await context.read<NoteCubit>().createNote(
            title: 'quickVoice.title'.tr(),
            contactId: 'assistant',
            contactName: 'contact.assistant'.tr(),
            alarmTime: time,
            repeatDays: const [RepeatUtils.dailySentinel],
            deliveryMode: _delivery,
            voiceNotePath: _paths.first,
            voiceNotePaths: _paths.skip(1).toList(),
          );
      if (note != null) {
        _paths.clear();
        if (mounted) await finishSupportedSave(context, service, choice, note);
      } else {
        _message('quickVoice.saveError');
      }
    } catch (_) {
      _message('quickVoice.saveError');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      } else {
        for (final path in _paths) {
          unawaited(_discard(path));
        }
      }
    }
  }

  void _message(String key) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(key.tr())));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _complete?.cancel();
    unawaited(_player.dispose());
    if (_recording && !_busy) unawaited(_recorder.cancelRecording());
    if (!_saving) {
      for (final path in _paths) {
        unawaited(_discard(path));
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).scaffoldBackgroundColor;
    const accent = Colors.pinkAccent;
    final enabled = !_saving && !_busy;
    final editing = enabled && !_recording;
    return PopScope(
      canPop: !_saving,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: 520,
              maxHeight: MediaQuery.sizeOf(context).height * .86),
          child: Neumorphic(
            style: NeumorphicStyle(
                depth: 8,
                intensity: .75,
                color: surface,
                boxShape:
                    NeumorphicBoxShape.roundRect(BorderRadius.circular(26))),
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                const Icon(Icons.graphic_eq_rounded, color: accent),
                const SizedBox(width: 10),
                Expanded(
                    child: Text('quickVoice.title'.tr(),
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold))),
                IconButton(
                    tooltip:
                        MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed:
                        _saving ? null : () => Navigator.maybePop(context),
                    icon: Neumorphic(
                        style: NeumorphicStyle(
                            color: surface,
                            depth: 3,
                            boxShape: const NeumorphicBoxShape.circle()),
                        padding: const EdgeInsets.all(8),
                        child: const Icon(Icons.close_rounded, size: 21))),
              ]),
              Flexible(
                  child: SingleChildScrollView(
                      child: Column(children: [
                const SizedBox(height: 22),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                    BoxShadow(
                        color: accent.withValues(alpha: _recording ? .48 : .16),
                        blurRadius: _recording ? 28 : 18,
                        spreadRadius: 4)
                  ]),
                  child: NeumorphicButton(
                    key: const Key('quick_voice_record'),
                    onPressed: enabled ? _toggleRecord : null,
                    style: NeumorphicStyle(
                        shape: NeumorphicShape.concave,
                        depth: _recording ? -5 : 8,
                        boxShape: const NeumorphicBoxShape.circle(),
                        color: surface),
                    padding: const EdgeInsets.all(30),
                    child: Icon(
                        _recording ? Icons.stop_rounded : Icons.mic_rounded,
                        size: 64,
                        color: accent,
                        semanticLabel: (_recording
                                ? 'quickVoice.stop'
                                : 'quickVoice.tapToRecord')
                            .tr()),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                    (_recording
                            ? 'quickVoice.stop'
                            : _paths.isEmpty
                                ? 'quickVoice.tapToRecord'
                                : 'quickVoice.again')
                        .tr(),
                    textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text('quickVoice.dailyAt'.tr(args: [_time.format(context)]),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall),
                for (var i = 0; i < _paths.length; i++)
                  Row(children: [
                    Expanded(
                        child: Text('${'quickVoice.recording'.tr()} ${i + 1}')),
                    IconButton(
                        tooltip: (_playing == i && !_paused
                                ? 'quickVoice.pause'
                                : 'quickVoice.play')
                            .tr(),
                        onPressed: editing ? () => _play(i) : null,
                        icon: Icon(_playing == i && !_paused
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded)),
                    IconButton(
                        tooltip: 'quickVoice.stop'.tr(),
                        onPressed: editing && _playing == i ? _stop : null,
                        icon: const Icon(Icons.stop_rounded)),
                    IconButton(
                        tooltip: 'quickVoice.delete'.tr(),
                        onPressed: editing ? () => _delete(i) : null,
                        icon: const Icon(Icons.delete_outline)),
                  ]),
              ]))),
              const SizedBox(height: 16),
              Neumorphic(
                style: NeumorphicStyle(
                  depth: 2,
                  color: surface,
                  boxShape: NeumorphicBoxShape.roundRect(
                    BorderRadius.circular(14),
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 2,
                ),
                child: NoteDeliverySwitch(
                  key: const Key('quick_voice_delivery'),
                  mode: _delivery,
                  compact: true,
                  onChanged: (mode) => setState(() => _delivery = mode),
                ),
              ),
              if (_delivery == NoteDeliveryMode.call && _loaded)
                AlarmConflictNotice(
                  alarmTime: _nextAlarmTime(),
                  repeatDays: const [RepeatUtils.dailySentinel],
                ),
              const SizedBox(height: 12),
              SizedBox(
                  width: double.infinity,
                  child: NeumorphicButton(
                    key: const Key('quick_voice_save'),
                    onPressed:
                        editing && _loaded && _paths.isNotEmpty ? _save : null,
                    style: NeumorphicStyle(
                        color: surface,
                        depth: 4,
                        boxShape: NeumorphicBoxShape.roundRect(
                            BorderRadius.circular(14))),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.check_rounded, color: accent),
                          const SizedBox(width: 8),
                          Flexible(
                              child: Text(
                                  (_saving
                                          ? 'quickVoice.saving'
                                          : 'quickVoice.save')
                                      .tr(),
                                  textAlign: TextAlign.center)),
                        ]),
                  )),
            ]),
          ),
        ),
      ),
    );
  }
}
