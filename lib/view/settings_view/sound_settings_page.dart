import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:clock_analog/services/sound_settings_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/common_widget/ringtone_picker_widget.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/settings_view/settings_card.dart';
import 'package:clock_analog/utils/localization_utils.dart';

class SoundSettingsPage extends StatefulWidget {
  final SoundSettingsService? soundService;
  final VoiceCustomizationService? prefsService;

  const SoundSettingsPage({super.key, this.soundService, this.prefsService});

  @override
  State<SoundSettingsPage> createState() => _SoundSettingsPageState();
}

class _SoundSettingsPageState extends State<SoundSettingsPage> {
  late final SoundSettingsService _sound =
      widget.soundService ?? SoundSettingsService();
  late final VoiceCustomizationService _prefs =
      widget.prefsService ?? VoiceCustomizationService();

  double? _draftVolume;

  String t(String key, String fallback) =>
      trOrFallback('soundSettings.$key', fallback);

  Future<void> _update(SoundPreferences value) => _sound.update(value);

  @override
  void initState() {
    super.initState();
    _sound.load();
    _prefs.load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(t('title', 'Ses ve Arama')),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: NeumorphicIconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: Icons.arrow_back_ios_new_rounded,
            iconSize: 20,
            onPressed: () => Navigator.pop(context),
          ),
        ),
      ),
      body: ValueListenableBuilder<SoundPreferences>(
        valueListenable: _sound.notifier,
        builder: (context, sound, _) =>
            ValueListenableBuilder<UserCustomizationPreferences>(
          valueListenable: _prefs.notifier,
          builder: (context, prefs, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: [
              _section(
                context,
                icon: Icons.volume_up_rounded,
                title: t('volumeTitle', 'Arama ses seviyesi'),
                child: Column(children: [
                  SwitchListTile.adaptive(
                    key: const Key('sound_follow_system_volume'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('followSystem', 'Sistem sesini kullan')),
                    subtitle: Text(t('followSystemHelp',
                        'Kapalıysa arama ses seviyesi aşağıdan ayarlanır.')),
                    value: sound.ringtoneVolume == null,
                    onChanged: (value) => _update(value
                        ? sound.copyWith(useSystemVolume: true)
                        : sound.copyWith(
                            ringtoneVolume: sound.ringtoneVolume ?? 0.7)),
                  ),
                  if (sound.ringtoneVolume != null)
                    Row(children: [
                      const Icon(Icons.volume_down_rounded),
                      Expanded(
                        child: Neumorphic(
                          style: NeumorphicStyle(
                            depth: -2,
                            color: Theme.of(context).scaffoldBackgroundColor,
                            boxShape: const NeumorphicBoxShape.stadium(),
                          ),
                          child: Slider(
                            key: const Key('sound_volume_slider'),
                            min: 0,
                            max: 1,
                            value: (_draftVolume ?? sound.ringtoneVolume!)
                                .clamp(0.0, 1.0),
                            onChanged: (value) =>
                                setState(() => _draftVolume = value),
                            onChangeEnd: (value) {
                              _draftVolume = null;
                              _update(sound.copyWith(ringtoneVolume: value));
                            },
                          ),
                        ),
                      ),
                      Text(
                          '${((_draftVolume ?? sound.ringtoneVolume!) * 100).round()}%'),
                    ]),
                ]),
              ),
              _section(
                context,
                icon: Icons.music_note_rounded,
                title: t('ringtoneTitle', 'Varsayılan zil sesi'),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t('ringtoneHelp',
                          'Yeni notlar bu seçimi kullanır; tek tek seçilmiş özel zil sesleri korunur.')),
                      const SizedBox(height: 10),
                      RingtonePickerWidget(
                        key: const Key('sound_default_ringtone_picker'),
                        selectedRingtonePath: prefs.defaultRingtonePath,
                        onRingtoneSelected: (path) => _prefs.update(path == null
                            ? prefs.copyWith(clearDefaultRingtonePath: true)
                            : prefs.copyWith(defaultRingtonePath: path)),
                      ),
                    ]),
              ),
              _section(
                context,
                icon: Icons.notifications_active_rounded,
                title: t('behaviorTitle', 'Arama davranışı'),
                child: Column(children: [
                  SwitchListTile.adaptive(
                    key: const Key('sound_vibration_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('vibration', 'Titreşim')),
                    subtitle: Text(t('vibrationHelp',
                        'Arama bildiriminde titreşimi kullan')),
                    value: sound.vibrationEnabled,
                    onChanged: (v) =>
                        _update(sound.copyWith(vibrationEnabled: v)),
                  ),
                  SwitchListTile.adaptive(
                    key: const Key('sound_silent_switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(t('silent', 'Sessiz mod')),
                    subtitle: Text(t('silentHelp',
                        'Zil sesini susturur; titreşim ayarı ayrı yönetilir. Not okuma ayrıca yönetilir.')),
                    value: sound.silentMode,
                    onChanged: (v) => _update(sound.copyWith(silentMode: v)),
                  ),
                ]),
              ),
              _section(
                context,
                icon: Icons.volume_mute_rounded,
                title: t('keyTitle', 'Donanım sessize alma tuşu'),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t('keyHelp',
                          'Gelen aramada seçtiğiniz tuş sessize alır.')),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final entry in <CallSilenceKey, String>{
                          CallSilenceKey.both: 'both',
                          CallSilenceKey.volumeUp: 'volumeUp',
                          CallSilenceKey.volumeDown: 'volumeDown',
                          CallSilenceKey.none: 'none',
                        }.entries)
                          NeumorphicButton(
                            key: Key('sound_key_${entry.value}'),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            style: NeumorphicStyle(
                              color: Theme.of(context).scaffoldBackgroundColor,
                              depth: sound.silenceKey == entry.key ? -2 : 3,
                              boxShape: NeumorphicBoxShape.roundRect(
                                  BorderRadius.circular(12)),
                            ),
                            onPressed: () =>
                                _update(sound.copyWith(silenceKey: entry.key)),
                            child: Text(t('key_${entry.value}', entry.value)),
                          ),
                      ]),
                    ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(BuildContext context,
          {required IconData icon,
          required String title,
          required Widget child}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: SettingsCard(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              NeumorphicIconBadge(
                  icon: icon,
                  iconColor: Theme.of(context).colorScheme.primary,
                  size: 38),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(title,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)))
            ]),
            const SizedBox(height: 10),
            child,
          ]),
        ),
      );
}
