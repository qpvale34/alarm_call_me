import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum CallSilenceKey {
  both,
  volumeUp,
  volumeDown,
  none;

  String get storageValue => name;

  static CallSilenceKey fromStorage(String? value) =>
      CallSilenceKey.values.firstWhere(
        (key) => key.storageValue == value,
        orElse: () => CallSilenceKey.both,
      );
}

@immutable
class SoundPreferences {
  const SoundPreferences({
    this.ringtoneVolume,
    this.vibrationEnabled = true,
    this.silentMode = false,
    this.silenceKey = CallSilenceKey.both,
  });

  final double? ringtoneVolume;
  final bool vibrationEnabled;
  final bool silentMode;
  final CallSilenceKey silenceKey;

  SoundPreferences copyWith({
    double? ringtoneVolume,
    bool useSystemVolume = false,
    bool? vibrationEnabled,
    bool? silentMode,
    CallSilenceKey? silenceKey,
  }) {
    return SoundPreferences(
      ringtoneVolume:
          useSystemVolume ? null : (ringtoneVolume ?? this.ringtoneVolume),
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      silentMode: silentMode ?? this.silentMode,
      silenceKey: silenceKey ?? this.silenceKey,
    );
  }

  SoundPreferences sanitized() {
    final volume = ringtoneVolume;
    return SoundPreferences(
      ringtoneVolume: volume == null || !volume.isFinite
          ? null
          : volume.clamp(0.0, 1.0).toDouble(),
      vibrationEnabled: vibrationEnabled,
      silentMode: silentMode,
      silenceKey: silenceKey,
    );
  }

  bool silencesKey(String key) {
    if (silenceKey == CallSilenceKey.none) return false;
    if (silenceKey == CallSilenceKey.both) {
      return key == 'volumeUp' || key == 'volumeDown' || key == 'volumeMute';
    }
    return (silenceKey == CallSilenceKey.volumeUp && key == 'volumeUp') ||
        (silenceKey == CallSilenceKey.volumeDown && key == 'volumeDown');
  }

  @override
  bool operator ==(Object other) =>
      other is SoundPreferences &&
      other.ringtoneVolume == ringtoneVolume &&
      other.vibrationEnabled == vibrationEnabled &&
      other.silentMode == silentMode &&
      other.silenceKey == silenceKey;

  @override
  int get hashCode => Object.hash(
        ringtoneVolume,
        vibrationEnabled,
        silentMode,
        silenceKey,
      );
}

class SoundSettingsService {
  static final SoundSettingsService _instance =
      SoundSettingsService._internal();
  factory SoundSettingsService() => _instance;
  SoundSettingsService._internal();

  static const String prefSoundRingtoneVolume = 'pref_sound_ringtone_volume';
  static const String prefSoundVibrationEnabled =
      'pref_sound_vibration_enabled';
  static const String prefSoundSilentMode = 'pref_sound_silent_mode';
  static const String prefCallSilenceKey = 'pref_call_silence_key';
  static const String prefCallVolumeMuteEnabled =
      'pref_call_volume_mute_enabled';

  final ValueNotifier<SoundPreferences> notifier =
      ValueNotifier<SoundPreferences>(const SoundPreferences());

  bool _loaded = false;
  Future<void> _writeQueue = Future<void>.value();

  SoundPreferences get current => notifier.value;

  Future<SoundPreferences> load({bool force = false}) async {
    if (_loaded && !force) return notifier.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final hasSilenceKey = prefs.containsKey(prefCallSilenceKey);
      final silenceKey = hasSilenceKey
          ? CallSilenceKey.fromStorage(prefs.getString(prefCallSilenceKey))
          : ((prefs.getBool(prefCallVolumeMuteEnabled) ?? true)
              ? CallSilenceKey.both
              : CallSilenceKey.none);
      final rawVolume = prefs.getString(prefSoundRingtoneVolume);
      final loaded = SoundPreferences(
        ringtoneVolume: rawVolume == null ? null : double.tryParse(rawVolume),
        vibrationEnabled: prefs.getBool(prefSoundVibrationEnabled) ?? true,
        silentMode: prefs.getBool(prefSoundSilentMode) ?? false,
        silenceKey: silenceKey,
      ).sanitized();
      notifier.value = loaded;
      _loaded = true;
    } catch (_) {
      // Keep in-memory defaults/state when persistence is unavailable.
    }
    return notifier.value;
  }

  Future<void> update(SoundPreferences next) {
    final sanitized = next.sanitized();
    notifier.value = sanitized;
    _loaded = true;
    _writeQueue = _writeQueue.then((_) async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final volume = sanitized.ringtoneVolume;
        if (volume == null) {
          await prefs.remove(prefSoundRingtoneVolume);
        } else {
          await prefs.setString(prefSoundRingtoneVolume, volume.toString());
        }
        await prefs.setBool(
          prefSoundVibrationEnabled,
          sanitized.vibrationEnabled,
        );
        await prefs.setBool(prefSoundSilentMode, sanitized.silentMode);
        await prefs.setString(
            prefCallSilenceKey, sanitized.silenceKey.storageValue);
        await prefs.setBool(
          prefCallVolumeMuteEnabled,
          sanitized.silenceKey != CallSilenceKey.none,
        );
      } catch (_) {
        // Keep in-memory state if persistence is unavailable.
      }
    });
    return _writeQueue;
  }

  @visibleForTesting
  void resetForTesting() {
    _loaded = false;
    _writeQueue = Future<void>.value();
    notifier.value = const SoundPreferences();
  }
}
