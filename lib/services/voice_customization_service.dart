import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User-selectable text & accent color palettes for interactive note content
/// (shown on active/past note cards, the note editor, and the active call screen).
enum NoteTextColorPalette {
  turquoise(
    storageValue: 'turquoise',
    labelKey: 'noteColor.turquoise',
    fallbackLabel: 'Turkuaz',
    swatch: Color(0xFF00ACC1),
    lightText: Color(0xFF007B83),
    lightAccent: Color(0xFF00ACC1),
    lightBorder: Color(0xFF80DEEA),
    lightBg: Color(0xFFE0F7FA),
    darkText: Color(0xFF4DD0E1),
    darkAccent: Color(0xFF26C6DA),
    darkBorder: Color(0xFF00838F),
    darkBg: Color(0xFF0F2F36),
    lightHashtagText: Color(0xFF006978),
    darkHashtagText: Color(0xFF80F5FF),
  ),
  ocean(
    storageValue: 'ocean',
    labelKey: 'noteColor.ocean',
    fallbackLabel: 'Okyanus Mavisi',
    swatch: Color(0xFF1E88E5),
    lightText: Color(0xFF1565C0),
    lightAccent: Color(0xFF1E88E5),
    lightBorder: Color(0xFF90CAF9),
    lightBg: Color(0xFFE3F2FD),
    darkText: Color(0xFF64B5F6),
    darkAccent: Color(0xFF42A5F5),
    darkBorder: Color(0xFF1565C0),
    darkBg: Color(0xFF0E2439),
    lightHashtagText: Color(0xFF0D47A1),
    darkHashtagText: Color(0xFF90CAF9),
  ),
  emerald(
    storageValue: 'emerald',
    labelKey: 'noteColor.emerald',
    fallbackLabel: 'Zümrüt Yeşili',
    swatch: Color(0xFF2E7D32),
    lightText: Color(0xFF1B5E20),
    lightAccent: Color(0xFF2E7D32),
    lightBorder: Color(0xFFA5D6A7),
    lightBg: Color(0xFFE8F5E9),
    darkText: Color(0xFF81C784),
    darkAccent: Color(0xFF66BB6A),
    darkBorder: Color(0xFF2E7D32),
    darkBg: Color(0xFF102A17),
    lightHashtagText: Color(0xFF1B5E20),
    darkHashtagText: Color(0xFFA5D6A7),
  ),
  indigo(
    storageValue: 'indigo',
    labelKey: 'noteColor.indigo',
    fallbackLabel: 'Mor / İndigo',
    swatch: Color(0xFF5E35B1),
    lightText: Color(0xFF4527A0),
    lightAccent: Color(0xFF5E35B1),
    lightBorder: Color(0xFFB39DDB),
    lightBg: Color(0xFFEDE7F6),
    darkText: Color(0xFFB39DDB),
    darkAccent: Color(0xFF9575CD),
    darkBorder: Color(0xFF512DA8),
    darkBg: Color(0xFF1D1536),
    lightHashtagText: Color(0xFF311B92),
    darkHashtagText: Color(0xFFD1C4E9),
  ),
  amber(
    storageValue: 'amber',
    labelKey: 'noteColor.amber',
    fallbackLabel: 'Kehribar',
    swatch: Color(0xFFEF6C00),
    lightText: Color(0xFFB45309),
    lightAccent: Color(0xFFEF6C00),
    lightBorder: Color(0xFFFFCC80),
    lightBg: Color(0xFFFFF3E0),
    darkText: Color(0xFFFFB74D),
    darkAccent: Color(0xFFFFA726),
    darkBorder: Color(0xFFE65100),
    darkBg: Color(0xFF33200B),
    lightHashtagText: Color(0xFF92400E),
    darkHashtagText: Color(0xFFFFE0B2),
  ),
  rose(
    storageValue: 'rose',
    labelKey: 'noteColor.rose',
    fallbackLabel: 'Gül Pembesi',
    swatch: Color(0xFFD81B60),
    lightText: Color(0xFFAD1457),
    lightAccent: Color(0xFFD81B60),
    lightBorder: Color(0xFFF48FB1),
    lightBg: Color(0xFFFCE4EC),
    darkText: Color(0xFFF48FB1),
    darkAccent: Color(0xFFEC407A),
    darkBorder: Color(0xFFC2185B),
    darkBg: Color(0xFF331120),
    lightHashtagText: Color(0xFF880E4F),
    darkHashtagText: Color(0xFFF8BBD0),
  ),
  graphite(
    storageValue: 'graphite',
    labelKey: 'noteColor.graphite',
    fallbackLabel: 'Klasik Koyu',
    swatch: Color(0xFF455A64),
    lightText: Color(0xFF263238),
    lightAccent: Color(0xFF546E7A),
    lightBorder: Color(0xFFB0BEC5),
    lightBg: Color(0xFFECEFF1),
    darkText: Color(0xFFE2E8F0),
    darkAccent: Color(0xFF94A3B8),
    darkBorder: Color(0xFF475569),
    darkBg: Color(0xFF1E293B),
    lightHashtagText: Color(0xFF37474F),
    darkHashtagText: Color(0xFFCBD5E1),
  );

  const NoteTextColorPalette({
    required this.storageValue,
    required this.labelKey,
    required this.fallbackLabel,
    required this.swatch,
    required this.lightText,
    required this.lightAccent,
    required this.lightBorder,
    required this.lightBg,
    required this.darkText,
    required this.darkAccent,
    required this.darkBorder,
    required this.darkBg,
    required this.lightHashtagText,
    required this.darkHashtagText,
  });

  final String storageValue;
  final String labelKey;
  final String fallbackLabel;
  final Color swatch;
  final Color lightText;
  final Color lightAccent;
  final Color lightBorder;
  final Color lightBg;
  final Color darkText;
  final Color darkAccent;
  final Color darkBorder;
  final Color darkBg;
  final Color lightHashtagText;
  final Color darkHashtagText;

  static NoteTextColorPalette fromStorage(String? value) {
    for (final palette in NoteTextColorPalette.values) {
      if (palette.storageValue == value) return palette;
    }
    return NoteTextColorPalette.turquoise;
  }
}

/// Immutable snapshot of all user-configurable voice, call, and editor
/// customization preferences.
@immutable
class UserCustomizationPreferences {
  // --- System TTS Voice Selection ---
  final String? selectedSystemVoiceName;
  final String? selectedSystemVoiceLocale;
  final bool offlineSystemVoicesOnly;

  /// `'auto'`, `'tr'`, `'en'`, or `'ar'`.
  final String readingLanguageMode;

  // --- Speech Tuning ---
  /// Unified playback speed multiplier (`0.6` .. `1.6`, default `1.0`).
  final double speechSpeed;

  /// System TTS pitch (`0.7` .. `1.4`, default `1.0`).
  final double speechPitch;

  /// Speech volume (`0.2` .. `1.0`, default `1.0`).
  final double speechVolume;

  /// How many times to read the note text automatically (`1` .. `3`).
  final int autoRepeatCount;

  /// Whether answering a call starts speaking automatically.
  final bool autoStartReadingOnAnswer;

  /// Whether to speak greeting/farewell around the note text.
  final bool speakGreetingEnabled;
  final String customGreeting;
  final String customFarewell;

  // --- Call & Reminder Personalization ---
  /// User-selected snooze duration buttons shown on ActiveCallScreen (minutes).
  final List<int> snoozePresets;
  final bool hapticsEnabled;
  final bool volumeButtonMutesCall;
  final bool confirmExitCall;

  // --- Note Editor Defaults ---
  final String defaultContactId;
  final String? defaultRingtonePath;
  final bool autoFocusContentOnNewNote;
  final bool showInfoBannerInEditor;
  final bool showHomeInfoBanner;
  final NoteTextColorPalette noteTextColorPalette;
  final NoteTextColorPalette titleColorPalette;

  static const List<int> availableSnoozeChoices = <int>[3, 5, 10, 15, 30, 60];
  static const List<int> defaultSnoozePresets = <int>[5, 10, 15];

  const UserCustomizationPreferences({
    this.selectedSystemVoiceName,
    this.selectedSystemVoiceLocale,
    this.offlineSystemVoicesOnly = true,
    this.readingLanguageMode = 'auto',
    this.speechSpeed = 1.0,
    this.speechPitch = 1.0,
    this.speechVolume = 1.0,
    this.autoRepeatCount = 1,
    this.autoStartReadingOnAnswer = true,
    this.speakGreetingEnabled = false,
    this.customGreeting = '',
    this.customFarewell = '',
    this.snoozePresets = defaultSnoozePresets,
    this.hapticsEnabled = true,
    this.volumeButtonMutesCall = true,
    this.confirmExitCall = true,
    this.defaultContactId = 'assistant',
    this.defaultRingtonePath,
    this.autoFocusContentOnNewNote = true,
    this.showInfoBannerInEditor = true,
    this.showHomeInfoBanner = false,
    this.noteTextColorPalette = NoteTextColorPalette.turquoise,
    this.titleColorPalette = NoteTextColorPalette.turquoise,
  });

  /// Maps unified [speechSpeed] (`0.6..1.6`) to `flutter_tts` rate (`0.3..0.85`).
  double get systemTtsRate => (0.5 * speechSpeed).clamp(0.28, 0.88);

  UserCustomizationPreferences copyWith({
    String? selectedSystemVoiceName,
    String? selectedSystemVoiceLocale,
    bool clearSelectedSystemVoice = false,
    bool? offlineSystemVoicesOnly,
    String? readingLanguageMode,
    double? speechSpeed,
    double? speechPitch,
    double? speechVolume,
    int? autoRepeatCount,
    bool? autoStartReadingOnAnswer,
    bool? speakGreetingEnabled,
    String? customGreeting,
    String? customFarewell,
    List<int>? snoozePresets,
    bool? hapticsEnabled,
    bool? volumeButtonMutesCall,
    bool? confirmExitCall,
    String? defaultContactId,
    String? defaultRingtonePath,
    bool clearDefaultRingtonePath = false,
    bool? autoFocusContentOnNewNote,
    bool? showInfoBannerInEditor,
    bool? showHomeInfoBanner,
    NoteTextColorPalette? noteTextColorPalette,
    NoteTextColorPalette? titleColorPalette,
  }) {
    return UserCustomizationPreferences(
      selectedSystemVoiceName: clearSelectedSystemVoice
          ? null
          : (selectedSystemVoiceName ?? this.selectedSystemVoiceName),
      selectedSystemVoiceLocale: clearSelectedSystemVoice
          ? null
          : (selectedSystemVoiceLocale ?? this.selectedSystemVoiceLocale),
      offlineSystemVoicesOnly:
          offlineSystemVoicesOnly ?? this.offlineSystemVoicesOnly,
      readingLanguageMode: readingLanguageMode ?? this.readingLanguageMode,
      speechSpeed: speechSpeed ?? this.speechSpeed,
      speechPitch: speechPitch ?? this.speechPitch,
      speechVolume: speechVolume ?? this.speechVolume,
      autoRepeatCount: autoRepeatCount ?? this.autoRepeatCount,
      autoStartReadingOnAnswer:
          autoStartReadingOnAnswer ?? this.autoStartReadingOnAnswer,
      speakGreetingEnabled: speakGreetingEnabled ?? this.speakGreetingEnabled,
      customGreeting: customGreeting ?? this.customGreeting,
      customFarewell: customFarewell ?? this.customFarewell,
      snoozePresets: snoozePresets != null
          ? List<int>.unmodifiable(snoozePresets)
          : this.snoozePresets,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      volumeButtonMutesCall:
          volumeButtonMutesCall ?? this.volumeButtonMutesCall,
      confirmExitCall: confirmExitCall ?? this.confirmExitCall,
      defaultContactId: defaultContactId ?? this.defaultContactId,
      defaultRingtonePath: clearDefaultRingtonePath
          ? null
          : (defaultRingtonePath ?? this.defaultRingtonePath),
      autoFocusContentOnNewNote:
          autoFocusContentOnNewNote ?? this.autoFocusContentOnNewNote,
      showInfoBannerInEditor:
          showInfoBannerInEditor ?? this.showInfoBannerInEditor,
      showHomeInfoBanner: showHomeInfoBanner ?? this.showHomeInfoBanner,
      noteTextColorPalette: noteTextColorPalette ?? this.noteTextColorPalette,
      titleColorPalette: titleColorPalette ?? this.titleColorPalette,
    );
  }

  UserCustomizationPreferences sanitized() {
    final cleanedSnooze =
        snoozePresets.where((m) => m >= 1 && m <= 180).toSet().toList()..sort();
    final safeSnooze =
        cleanedSnooze.isEmpty ? defaultSnoozePresets : cleanedSnooze;
    final safeLang =
        const <String>{'auto', 'tr', 'en', 'ar'}.contains(readingLanguageMode)
            ? readingLanguageMode
            : 'auto';

    return copyWith(
      readingLanguageMode: safeLang,
      speechSpeed: speechSpeed.clamp(0.6, 1.6).toDouble(),
      speechPitch: speechPitch.clamp(0.7, 1.4).toDouble(),
      speechVolume: speechVolume.clamp(0.2, 1.0).toDouble(),
      autoRepeatCount: autoRepeatCount.clamp(1, 3),
      snoozePresets: safeSnooze,
      customGreeting: customGreeting.trim(),
      customFarewell: customFarewell.trim(),
    );
  }
}

/// Singleton persisted store for system TTS & app customization preferences.
class VoiceCustomizationService {
  static final VoiceCustomizationService _instance =
      VoiceCustomizationService._internal();
  factory VoiceCustomizationService() => _instance;
  VoiceCustomizationService._internal();

  static const String _kSystemVoiceName = 'pref_tts_system_voice_name';
  static const String _kSystemVoiceLocale = 'pref_tts_system_voice_locale';
  static const String _kOfflineOnly = 'pref_tts_offline_system_only';
  static const String _kReadingLang = 'pref_tts_reading_language';
  static const String _kSpeed = 'pref_tts_speed_v2';
  static const String _kPitch = 'pref_tts_pitch_v2';
  static const String _kVolume = 'pref_tts_volume_v2';
  static const String _kRepeatCount = 'pref_tts_repeat_count';
  static const String _kAutoStartRead = 'pref_call_auto_start_read';
  static const String _kSpeakGreeting = 'pref_tts_speak_greeting';
  static const String _kCustomGreeting = 'pref_tts_custom_greeting';
  static const String _kCustomFarewell = 'pref_tts_custom_farewell';
  static const String _kSnoozePresets = 'pref_call_snooze_presets';
  static const String _kHaptics = 'pref_call_haptics_enabled';
  static const String _kVolumeMute = 'pref_call_volume_mute_enabled';
  static const String _kConfirmExit = 'pref_call_confirm_exit';
  static const String _kDefaultContact = 'pref_editor_default_contact_id';
  static const String _kDefaultRingtone = 'pref_editor_default_ringtone';
  static const String _kAutoFocusContent = 'pref_editor_auto_focus_content';
  static const String _kShowInfoBanner = 'pref_editor_show_info_banner';
  static const String _kShowHomeInfoBanner = 'pref_home_show_info_banner';
  static const String _kNoteTextColorPalette = 'pref_note_text_color_palette';
  static const String _kTitleColorPalette = 'pref_title_color_palette';

  final ValueNotifier<UserCustomizationPreferences> notifier =
      ValueNotifier<UserCustomizationPreferences>(
    const UserCustomizationPreferences(),
  );

  bool _loaded = false;

  UserCustomizationPreferences get current => notifier.value;

  Future<UserCustomizationPreferences> load({bool force = false}) async {
    if (_loaded && !force) return notifier.value;
    try {
      final prefs = await SharedPreferences.getInstance();
      final rawSnooze = prefs.getStringList(_kSnoozePresets);
      final parsedSnooze =
          rawSnooze?.map((s) => int.tryParse(s)).whereType<int>().toList() ??
              UserCustomizationPreferences.defaultSnoozePresets;

      final loaded = UserCustomizationPreferences(
        selectedSystemVoiceName: prefs.getString(_kSystemVoiceName),
        selectedSystemVoiceLocale: prefs.getString(_kSystemVoiceLocale),
        offlineSystemVoicesOnly: prefs.getBool(_kOfflineOnly) ?? true,
        readingLanguageMode: prefs.getString(_kReadingLang) ?? 'auto',
        speechSpeed: prefs.getDouble(_kSpeed) ?? 1.0,
        speechPitch: prefs.getDouble(_kPitch) ?? 1.0,
        speechVolume: prefs.getDouble(_kVolume) ?? 1.0,
        autoRepeatCount: prefs.getInt(_kRepeatCount) ?? 1,
        autoStartReadingOnAnswer: prefs.getBool(_kAutoStartRead) ?? true,
        speakGreetingEnabled: prefs.getBool(_kSpeakGreeting) ?? false,
        customGreeting: prefs.getString(_kCustomGreeting) ?? '',
        customFarewell: prefs.getString(_kCustomFarewell) ?? '',
        snoozePresets: parsedSnooze,
        hapticsEnabled: prefs.getBool(_kHaptics) ?? true,
        volumeButtonMutesCall: prefs.getBool(_kVolumeMute) ?? true,
        confirmExitCall: prefs.getBool(_kConfirmExit) ?? true,
        defaultContactId: prefs.getString(_kDefaultContact) ?? 'assistant',
        defaultRingtonePath: prefs.getString(_kDefaultRingtone),
        autoFocusContentOnNewNote: prefs.getBool(_kAutoFocusContent) ?? true,
        showInfoBannerInEditor: prefs.getBool(_kShowInfoBanner) ?? true,
        showHomeInfoBanner: prefs.getBool(_kShowHomeInfoBanner) ?? false,
        noteTextColorPalette: NoteTextColorPalette.fromStorage(
          prefs.getString(_kNoteTextColorPalette),
        ),
        titleColorPalette: NoteTextColorPalette.fromStorage(
          prefs.getString(_kTitleColorPalette),
        ),
      ).sanitized();

      notifier.value = loaded;
      _loaded = true;
    } catch (_) {
      // Safe fallback in headless tests without SharedPreferences binding.
    }
    return notifier.value;
  }

  Future<void> update(UserCustomizationPreferences next) async {
    final sanitized = next.sanitized();
    notifier.value = sanitized;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await _setOrRemoveString(
        prefs,
        _kSystemVoiceName,
        sanitized.selectedSystemVoiceName,
      );
      await _setOrRemoveString(
        prefs,
        _kSystemVoiceLocale,
        sanitized.selectedSystemVoiceLocale,
      );
      await prefs.setBool(_kOfflineOnly, sanitized.offlineSystemVoicesOnly);
      await prefs.setString(_kReadingLang, sanitized.readingLanguageMode);
      await prefs.setDouble(_kSpeed, sanitized.speechSpeed);
      await prefs.setDouble(_kPitch, sanitized.speechPitch);
      await prefs.setDouble(_kVolume, sanitized.speechVolume);
      await prefs.setInt(_kRepeatCount, sanitized.autoRepeatCount);
      await prefs.setBool(_kAutoStartRead, sanitized.autoStartReadingOnAnswer);
      await prefs.setBool(_kSpeakGreeting, sanitized.speakGreetingEnabled);
      await prefs.setString(_kCustomGreeting, sanitized.customGreeting);
      await prefs.setString(_kCustomFarewell, sanitized.customFarewell);
      await prefs.setStringList(
        _kSnoozePresets,
        sanitized.snoozePresets.map((m) => m.toString()).toList(),
      );
      await prefs.setBool(_kHaptics, sanitized.hapticsEnabled);
      await prefs.setBool(_kVolumeMute, sanitized.volumeButtonMutesCall);
      await prefs.setBool(_kConfirmExit, sanitized.confirmExitCall);
      await prefs.setString(_kDefaultContact, sanitized.defaultContactId);
      await _setOrRemoveString(
        prefs,
        _kDefaultRingtone,
        sanitized.defaultRingtonePath,
      );
      await prefs.setBool(
        _kAutoFocusContent,
        sanitized.autoFocusContentOnNewNote,
      );
      await prefs.setBool(_kShowInfoBanner, sanitized.showInfoBannerInEditor);
      await prefs.setBool(_kShowHomeInfoBanner, sanitized.showHomeInfoBanner);
      await prefs.setString(
        _kNoteTextColorPalette,
        sanitized.noteTextColorPalette.storageValue,
      );
      await prefs.setString(
        _kTitleColorPalette,
        sanitized.titleColorPalette.storageValue,
      );
    } catch (_) {
      // Keep in-memory state if persistence unavailable.
    }
  }

  Future<void> resetToDefaults() =>
      update(const UserCustomizationPreferences());

  Future<void> _setOrRemoveString(
    SharedPreferences prefs,
    String key,
    String? value,
  ) async {
    if (value == null || value.isEmpty) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }

  @visibleForTesting
  void resetForTesting() {
    _loaded = false;
    notifier.value = const UserCustomizationPreferences();
  }
}
