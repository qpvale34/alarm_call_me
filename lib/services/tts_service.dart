import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/interactive_note_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter_tts/flutter_tts.dart';

/// Represents a single Android/iOS system TTS voice exposed by `flutter_tts`.
@immutable
class SystemTtsVoice {
  final String name;
  final String locale;
  final bool isOffline;
  final String? quality;
  final String? gender;
  final String? pitch;

  const SystemTtsVoice({
    required this.name,
    required this.locale,
    required this.isOffline,
    this.quality,
    this.gender,
    this.pitch,
  });

  String get languageCode => locale.toLowerCase().split(RegExp(r'[-_]'))[0];

  static final _genderToken =
      RegExp(r'(?:^|[^a-z])(female|male)(?:[^a-z]|$)', caseSensitive: false);
  static final _pitchToken = RegExp(
      r'(?:^|[^a-z])(?:(high|low)[-_ ]?pitch(?:ed)?|pitch[-_ ]?(high|low))(?:[^a-z]|$)',
      caseSensitive: false);

  String? get reportedGender =>
      (_genderToken.firstMatch(gender ?? '') ?? _genderToken.firstMatch(name))
          ?.group(1)
          ?.toLowerCase();

  bool get isFemale => reportedGender == 'female';

  String? get reportedPitch {
    final value = pitch?.trim().toLowerCase();
    if (value == 'high' || value == 'low') return value;
    final match = _pitchToken.firstMatch(name);
    return (match?.group(1) ?? match?.group(2))?.toLowerCase();
  }

  String get variantName {
    final shortName = name
        .replaceFirst(
            RegExp(r'^[a-z]{2,3}[-_][a-z]{2}[-_]x[-_]', caseSensitive: false),
            '')
        .replaceFirst(
            RegExp(r'[-_](local|network)$', caseSensitive: false), '');
    return shortName.isEmpty ? name : shortName;
  }

  String get friendlyLabel {
    final cleaned = name
        .replaceAll(
          RegExp(r'^[a-z]{2}[-_][a-z]{2}[-_]x[-_]', caseSensitive: false),
          '',
        )
        .replaceAll('-local', '')
        .replaceAll('-network', '')
        .replaceAll('_', ' ');
    final tag = isOffline ? 'Offline' : 'Online';
    return '$cleaned ($locale • $tag)';
  }
}

enum AndroidTtsDataAction { installScreen, settings, unavailable }

/// Reads notes and previews voices with the system text-to-speech engine.
class TtsService {
  static final TtsService _instance = TtsService._internal();
  factory TtsService() => _instance;
  TtsService._internal();

  static const MethodChannel _ttsSettingsChannel = MethodChannel(
    'com.notecaller.app/tts_settings',
  );

  final FlutterTts _flutterTts = FlutterTts();
  final VoiceCustomizationService _prefsService = VoiceCustomizationService();

  Future<void>? _initializingSystem;
  UserCustomizationPreferences? _appliedSystemPreferences;
  String? _appliedSystemLanguage;
  (String, String)? _appliedNoteVoice;
  Future<void> _pendingConfiguration = Future<void>.value();
  int? _previewOperation;
  bool _isSpeaking = false;
  int _operation = 0;
  void Function()? _completionHandler;

  bool get isSpeaking => _isSpeaking;

  Future<void> init({String? localeCode}) async {
    await _initializeSystem();
    await applySystemPreferences(localeCode: localeCode);
  }

  Future<void> _initializeSystem() =>
      _initializingSystem ??= _configureSystem();

  Future<void> _configureSystem() async {
    _flutterTts.setErrorHandler((msg) {
      AppLogger.log('TTS Error: $msg');
    });

    try {
      await _flutterTts.awaitSpeakCompletion(true);
    } catch (_) {}
  }

  /// Resolves the target language code (`'tr'`, `'en'`) combining user
  /// preference and active app locale.
  String resolveTargetLanguage(String? appLocaleCode) {
    final prefLang = _prefsService.current.readingLanguageMode;
    if (prefLang == 'en' || prefLang == 'tr') return prefLang;
    final normalized = (appLocaleCode ?? 'tr').toLowerCase().split(
          RegExp(r'[-_]'),
        )[0];
    if (normalized == 'en' || normalized == 'tr') {
      return normalized;
    }
    return 'tr';
  }

  static String _toTtsLanguageTag(String langCode) {
    switch (langCode.toLowerCase()) {
      case 'en':
        return 'en-US';
      default:
        return 'tr-TR';
    }
  }

  /// Applies saved speed, pitch, volume, language, and offline system voice to
  /// `flutter_tts`.
  Future<void> applySystemPreferences({String? localeCode}) =>
      _withConfiguration(() async {
        if (_isSpeaking) return;
        await _applySystemPreferences(localeCode);
      });

  Future<T> _withConfiguration<T>(Future<T> Function() configure) {
    final applying = _pendingConfiguration.then((_) => configure());
    _pendingConfiguration = applying.then<void>(
      (_) {},
      onError: (Object _, StackTrace __) {},
    );
    return applying;
  }

  Future<void> _applySystemPreferences(
    String? localeCode, {
    (String, String)? noteVoice,
  }) async {
    final prefs = await _prefsService.load();
    final targetLang = resolveTargetLanguage(localeCode);
    final languageTag = _toTtsLanguageTag(targetLang);
    if (identical(_appliedSystemPreferences, prefs) &&
        _appliedSystemLanguage == languageTag &&
        _appliedNoteVoice == noteVoice) {
      return;
    }

    try {
      _appliedSystemPreferences = null;
      if (noteVoice != null) {
        // A restored note may refer to a voice absent from this device.
        try {
          if (await _flutterTts.setLanguage(noteVoice.$2) == 1 &&
              await _setVoice(noteVoice.$1, noteVoice.$2) == 1) {
            await _applySpeechTuning(prefs);
            _appliedSystemPreferences = prefs;
            _appliedSystemLanguage = languageTag;
            _appliedNoteVoice = noteVoice;
            return;
          }
        } catch (error) {
          AppLogger.log('Note voice unavailable: $error');
        }
      }
      await _flutterTts.setLanguage(languageTag);
      final name = prefs.selectedSystemVoiceName;
      final savedLocale = prefs.selectedSystemVoiceLocale;
      final savedLanguage =
          savedLocale?.toLowerCase().split(RegExp(r'[-_]'))[0];
      if (name != null &&
          name.isNotEmpty &&
          (savedLanguage == null || savedLanguage == targetLang)) {
        await _setVoice(name, savedLocale ?? languageTag);
      } else {
        final voices = await getAvailableSystemVoices(
          languageFilter: targetLang,
          offlineOnly: prefs.offlineSystemVoicesOnly,
        );
        if (voices.isNotEmpty) {
          await _setVoice(voices.first.name, voices.first.locale);
        }
      }
      await _applySpeechTuning(prefs);
      _appliedSystemPreferences = prefs;
      _appliedSystemLanguage = languageTag;
      _appliedNoteVoice = null;
    } catch (e) {
      AppLogger.log('TTS Service: Error applying system prefs: $e');
    }
  }

  Future<dynamic> _setVoice(String name, String locale) =>
      _flutterTts.setVoice(<String, String>{'name': name, 'locale': locale});

  Future<void> _applySpeechTuning(UserCustomizationPreferences prefs) async {
    await _flutterTts.setSpeechRate(prefs.systemTtsRate);
    await _flutterTts.setVolume(prefs.speechVolume);
    await _flutterTts.setPitch(prefs.speechPitch);
  }

  /// Enumerates installed voices and sorts the best local choices first.
  Future<List<SystemTtsVoice>> getAvailableSystemVoices({
    String? languageFilter,
    bool offlineOnly = false,
  }) async {
    try {
      final raw = await _flutterTts.getVoices;
      if (raw is! List) return const <SystemTtsVoice>[];

      final normalizedFilter = languageFilter?.toLowerCase().split(
            RegExp(r'[-_]'),
          )[0];

      final parsed = <SystemTtsVoice>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final features = item['features']
                ?.toString()
                .split('\t')
                .map((feature) => feature.trim().toLowerCase())
                .toSet() ??
            const <String>{};
        if (features.contains('notinstalled')) continue;
        String? featureValue(String key, List<String> values) {
          for (final value in values) {
            if ((key == 'gender' && features.contains(value)) ||
                features.contains('$key:$value') ||
                features.contains('$key=$value')) {
              return value;
            }
          }
          return null;
        }

        final name = item['name']?.toString().trim() ?? '';
        final locale = item['locale']?.toString().trim() ?? '';
        if (name.isEmpty || locale.isEmpty) continue;

        final isOffline = _inferIsOfflineVoice(item, name);
        if (offlineOnly && !isOffline) continue;

        final voice = SystemTtsVoice(
          name: name,
          locale: locale,
          isOffline: isOffline,
          quality: item['quality']?.toString(),
          gender: item['gender']?.toString() ??
              featureValue('gender', const ['female', 'male']),
          pitch: item['pitch']?.toString() ??
              featureValue('pitch', const ['high', 'low']),
        );

        if (normalizedFilter != null &&
            normalizedFilter.isNotEmpty &&
            voice.languageCode != normalizedFilter) {
          continue;
        }
        parsed.add(voice);
      }

      parsed.sort((a, b) {
        // Offline voices first
        if (a.isOffline != b.isOffline) return a.isOffline ? -1 : 1;
        // Local high/enhanced voices next
        final scoreA = _voiceQualityScore(a);
        final scoreB = _voiceQualityScore(b);
        if (scoreA != scoreB) return scoreB.compareTo(scoreA);
        return a.name.compareTo(b.name);
      });

      return parsed;
    } catch (e) {
      AppLogger.log('TTS Service: Error listing system voices: $e');
      return const <SystemTtsVoice>[];
    }
  }

  @visibleForTesting
  static bool inferIsOfflineVoiceForTest(
    Map<dynamic, dynamic> raw,
    String name,
  ) =>
      _inferIsOfflineVoice(raw, name);

  static bool _inferIsOfflineVoice(Map<dynamic, dynamic> raw, String name) {
    final netReq =
        raw['network_required'] ?? raw['isNetworkConnectionRequired'];
    if (netReq is bool) return !netReq;
    if (netReq is num) return netReq == 0;
    if (netReq is String) {
      final lower = netReq.toLowerCase();
      if (lower == 'true' || lower == '1') return false;
      if (lower == 'false' || lower == '0') return true;
    }
    final lowerName = name.toLowerCase();
    return lowerName.endsWith('-local') || lowerName.endsWith('_local');
  }

  static int _voiceQualityScore(SystemTtsVoice voice) {
    var score = 0;
    final lower = voice.name.toLowerCase();
    if (lower.contains('local')) score += 4;
    if (lower.contains('enhanced') || lower.contains('natural')) score += 3;
    if (lower.contains('high') || lower.contains('premium')) score += 2;
    final q = voice.quality?.toLowerCase() ?? '';
    if (q.contains('high') || q == '400' || q == '500') score += 3;
    return score;
  }

  /// Opens native Android Text-to-Speech settings screen so users can inspect
  /// or switch system TTS engines.
  Future<bool> openAndroidTtsSettings() async {
    try {
      final ok = await _ttsSettingsChannel.invokeMethod<bool>(
        'openTtsSettings',
      );
      return ok ?? false;
    } catch (e) {
      AppLogger.log('openAndroidTtsSettings error: $e');
      return false;
    }
  }

  /// Opens the engine's voice-data manager or Android's TTS settings.
  /// Android lets the user choose the language inside the engine's UI.
  Future<AndroidTtsDataAction> openAndroidInstallTtsData({
    String? languageCode,
  }) async {
    try {
      final action = await _ttsSettingsChannel.invokeMethod<String>(
        'installTtsData',
      );
      return switch (action) {
        'installScreen' => AndroidTtsDataAction.installScreen,
        'settings' => AndroidTtsDataAction.settings,
        _ => AndroidTtsDataAction.unavailable,
      };
    } catch (e) {
      AppLogger.log('installTtsData error: $e');
      return AndroidTtsDataAction.unavailable;
    }
  }

  Future<void> speak(String text,
      {String? localeCode, (String, String)? noteVoice}) async {
    final spoken = InteractiveNoteParser.toSpokenText(
      removeEmojiSequences(text),
    ).trim();
    if (spoken.isEmpty) return;
    await _speakSegments(<String>[spoken], localeCode, noteVoice: noteVoice);
  }

  // Keep flags, skin tones, keycaps and joined family symbols together.
  static bool _isEmoji(String character) {
    final code = character.runes.first;
    return character.contains('\uFE0F') ||
        character.contains('\u20E3') ||
        (code >= 0x1F000 && code <= 0x1FAFF) ||
        (code >= 0x2600 && code <= 0x27BF) ||
        (code >= 0x23E9 && code <= 0x23F3) ||
        (code >= 0x25FB && code <= 0x25FE) ||
        (code >= 0x2B1B && code <= 0x2B1C) ||
        code == 0x231A ||
        code == 0x231B ||
        code == 0x2B50 ||
        code == 0x2B55;
  }

  /// Preserve word and line boundaries for the checklist parser.
  @visibleForTesting
  static String removeEmojiSequences(String text) {
    return text.characters
        .map((character) => _isEmoji(character) ? ' ' : character)
        .join()
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .join('\n')
        .trim();
  }

  /// Uses an explicit preview language without writing voice preferences.
  /// The next call reapplies its saved system voice before speaking.
  Future<bool> previewSystemVoice(
    String text, {
    required String languageCode,
    SystemTtsVoice? voice,
  }) async {
    final spokenPreview = removeEmojiSequences(text).trim();
    if (_isSpeaking || spokenPreview.isEmpty) return false;
    final operation = ++_operation;
    _previewOperation = operation;
    _isSpeaking = true;
    try {
      await _initializeSystem();
      final prefs = await _prefsService.load();
      final voices = voice == null
          ? await getAvailableSystemVoices(
              languageFilter: languageCode,
              offlineOnly: prefs.offlineSystemVoicesOnly,
            )
          : <SystemTtsVoice>[voice];
      if (operation != _operation) return false;
      var preview = voices.isEmpty ? null : voices.first;
      for (final candidate in voices) {
        if (candidate.name == prefs.selectedSystemVoiceName &&
            (prefs.selectedSystemVoiceLocale == null ||
                candidate.locale == prefs.selectedSystemVoiceLocale)) {
          preview = candidate;
          break;
        }
      }
      final previewVoice = preview;
      final configured = await _withConfiguration(() async {
        if (operation != _operation) return false;
        _appliedSystemPreferences = null;
        if (await _flutterTts.setLanguage(
              previewVoice?.locale ?? _toTtsLanguageTag(languageCode),
            ) !=
            1) {
          return false;
        }
        if (previewVoice != null &&
            await _setVoice(previewVoice.name, previewVoice.locale) != 1) {
          return false;
        }
        await _applySpeechTuning(prefs);
        return true;
      });
      if (!configured || operation != _operation) return false;
      return await _flutterTts.speak(spokenPreview) == 1 &&
          operation == _operation;
    } catch (e) {
      AppLogger.log('TTS Service: Preview error: $e');
      return false;
    } finally {
      if (_previewOperation == operation) _previewOperation = null;
      if (operation == _operation) _isSpeaking = false;
    }
  }

  /// Primes system TTS while the incoming call rings.
  Future<void> prepareCall(
      {String? localeCode, String? text, (String, String)? noteVoice}) async {
    await _initializeSystem();
    await _withConfiguration(() async {
      if (!_isSpeaking) {
        await _applySystemPreferences(localeCode, noteVoice: noteVoice);
      }
    });
  }

  Future<void> speakConversation({
    required String text,
    required String greeting,
    required String farewell,
    bool includeFarewell = true,
    String? localeCode,
    (String, String)? noteVoice,
  }) async {
    final prefs = await _prefsService.load();
    final spokenNote = InteractiveNoteParser.toSpokenText(
      removeEmojiSequences(text),
    ).trim();
    final effectiveGreeting = prefs.speakGreetingEnabled
        ? (prefs.customGreeting.isNotEmpty ? prefs.customGreeting : greeting)
        : '';
    final effectiveFarewell = includeFarewell && prefs.speakGreetingEnabled
        ? (prefs.customFarewell.isNotEmpty ? prefs.customFarewell : farewell)
        : '';
    final spokenGreeting = removeEmojiSequences(effectiveGreeting).trim();
    final spokenFarewell = removeEmojiSequences(effectiveFarewell).trim();

    final segments = <String>[
      if (spokenGreeting.isNotEmpty) spokenGreeting,
      if (spokenNote.isNotEmpty)
        for (var i = 0; i < prefs.autoRepeatCount; i++) spokenNote,
      if (spokenFarewell.isNotEmpty) spokenFarewell,
    ];
    if (segments.isEmpty) {
      _completionHandler?.call();
      return;
    }
    await _speakSegments(segments, localeCode, noteVoice: noteVoice);
  }

  Future<void> _speakSegments(
    List<String> segments,
    String? localeCode, {
    (String, String)? noteVoice,
  }) async {
    final operation = ++_operation;
    try {
      final interrupt = _isSpeaking;
      _isSpeaking = true;
      if (interrupt) await _flutterTts.stop();
      if (operation != _operation) return;
      await _initializeSystem();
      await _withConfiguration(() async {
        if (operation == _operation) {
          await _applySystemPreferences(localeCode, noteVoice: noteVoice);
        }
      });
      for (final segment in segments) {
        if (operation != _operation || await _flutterTts.speak(segment) != 1) {
          return;
        }
      }
      if (operation == _operation) {
        _isSpeaking = false;
        _completionHandler?.call();
      }
    } finally {
      if (operation == _operation) _isSpeaking = false;
    }
  }

  /// Stops the reader preview if it still owns system playback.
  Future<void> stopPreview() async {
    if (_previewOperation != _operation) return;
    await stop();
  }

  Future<void> stop() async {
    ++_operation;
    _isSpeaking = false;
    try {
      await _flutterTts.stop();
    } catch (_) {}
  }

  Future<void> pause() async {
    ++_operation;
    _isSpeaking = false;
    try {
      await _flutterTts.pause();
    } catch (_) {}
  }

  /// Call playback restarts when the system TTS backend cannot resume in place.
  Future<bool> resume() async => false;

  Future<void> setSpeechRate(double rate) async {
    await _flutterTts.setSpeechRate(rate.clamp(0.2, 1.0));
  }

  Future<void> setVolume(double volume) async {
    await _flutterTts.setVolume(volume.clamp(0.0, 1.0));
  }

  Future<void> setPitch(double pitch) async {
    await _flutterTts.setPitch(pitch.clamp(0.5, 2.0));
  }

  Future<List<String>> getLanguages() async {
    final languages = await _flutterTts.getLanguages;
    return List<String>.from(languages);
  }

  Future<bool> isLanguageAvailable(String language) async {
    return await _flutterTts.isLanguageAvailable(language);
  }

  void setCompletionHandler(void Function()? callback) {
    _completionHandler = callback;
  }

  Future<void> dispose() => stop();
}
