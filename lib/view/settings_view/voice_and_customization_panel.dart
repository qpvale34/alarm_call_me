import 'dart:async';
import 'dart:ui' as ui;

import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'package:clock_analog/view/common_widget/premium_badge.dart';
import 'package:clock_analog/model/template_contact.dart';
import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Selects the reader and personalization settings shown on this page.
enum VoiceCustomizationSection { all, voiceAndTest, callAndEditor }

class VoiceAndCustomizationPanel extends StatefulWidget {
  final VoiceCustomizationService? prefsService;
  final TtsService? ttsService;
  final PremiumService? premiumService;
  final Future<List<SystemTtsVoice>> Function({
    String? languageFilter,
    bool offlineOnly,
  })? systemVoicesLoader;
  final VoiceCustomizationSection section;

  const VoiceAndCustomizationPanel({
    super.key,
    this.prefsService,
    this.ttsService,
    this.premiumService,
    this.systemVoicesLoader,
    this.section = VoiceCustomizationSection.all,
  });

  @override
  State<VoiceAndCustomizationPanel> createState() =>
      _VoiceAndCustomizationPanelState();
}

class _VoiceAndCustomizationPanelState extends State<VoiceAndCustomizationPanel>
    with WidgetsBindingObserver {
  static const _languageNames = {
    'tr': 'Türkçe',
    'en': 'English',
    'ar': 'العربية',
  };

  late final VoiceCustomizationService _prefsService =
      widget.prefsService ?? VoiceCustomizationService();
  late final TtsService _ttsService = widget.ttsService ?? TtsService();
  late final TextEditingController _greetingController;
  late final TextEditingController _farewellController;
  final _samplePhraseController = TextEditingController();

  List<SystemTtsVoice> _systemVoices = const [];
  int _voiceRefresh = 0;
  bool _loadingVoices = true;
  bool _testingVoice = false;
  bool _stoppingPreview = false;
  String? _previewLanguage;

  bool get _showsVoice =>
      widget.section != VoiceCustomizationSection.callAndEditor;

  @override
  void initState() {
    super.initState();
    final prefs = _prefsService.current;
    _greetingController = TextEditingController(text: prefs.customGreeting);
    _farewellController = TextEditingController(text: prefs.customFarewell);
    if (_showsVoice) WidgetsBinding.instance.addObserver(this);
    unawaited(_loadPreferences());
  }

  Future<void> _loadPreferences() async {
    final prefs = await _prefsService.load();
    if (!mounted) return;
    _greetingController.text = prefs.customGreeting;
    _farewellController.text = prefs.customFarewell;
    if (_showsVoice) await _refreshSystemVoices();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_showsVoice && state == AppLifecycleState.resumed) {
      unawaited(_refreshSystemVoices());
    }
  }

  @override
  void dispose() {
    if (_showsVoice) WidgetsBinding.instance.removeObserver(this);
    if (_testingVoice) unawaited(_ttsService.stopPreview());
    _greetingController.dispose();
    _farewellController.dispose();
    _samplePhraseController.dispose();
    super.dispose();
  }

  bool _requestingPremium = false;

  Future<bool> _ensurePremiumFeatureAccess() async {
    if (_requestingPremium) return false;
    _requestingPremium = true;
    try {
      return await ensurePremiumAccess(
            Navigator.of(context),
            service: widget.premiumService,
          ) &&
          mounted;
    } finally {
      _requestingPremium = false;
    }
  }

  Future<void> _updatePrefs(UserCustomizationPreferences next) async {
    final current = _prefsService.current;
    if ((next.noteTextColorPalette != current.noteTextColorPalette ||
            next.titleColorPalette != current.titleColorPalette) &&
        !await _ensurePremiumFeatureAccess()) {
      return;
    }
    await _prefsService.update(next);
  }

  Future<void> _saveReaderPhrases() async {
    await _updatePrefs(
      _prefsService.current.copyWith(
        customGreeting: _greetingController.text.trim(),
        customFarewell: _farewellController.text.trim(),
      ),
    );
    if (mounted) _notify('voiceStudio.readerPhrasesSaved'.tr());
  }

  void _notify(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : null,
      ),
    );
  }

  Widget _neumorphicCard({
    Key? key,
    bool readerCard = false,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Neumorphic(
        key: key,
        style: NeumorphicStyle(
          depth: readerCard ? 8 : 3,
          intensity: readerCard ? 0.75 : 0.55,
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShape: NeumorphicBoxShape.roundRect(
            BorderRadius.circular(readerCard ? 26 : 16),
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: EdgeInsets.all(readerCard ? 18 : 14),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _voiceSectionCard({
    required Key key,
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    Widget? trailing,
    required List<Widget> children,
  }) {
    return _neumorphicCard(
      key: key,
      readerCard: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _neumorphicHeaderIcon(icon, color, size: 34, iconSize: 17),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _neumorphicHeaderIcon(
    IconData icon,
    Color accentColor, {
    double size = 40,
    double iconSize = 20,
    double radius = 12,
  }) {
    return Neumorphic(
      style: NeumorphicStyle(
        depth: 3,
        intensity: 0.70,
        surfaceIntensity: 0.25,
        shape: NeumorphicShape.convex,
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(radius)),
        border: NeumorphicBorder(
          color: accentColor.withValues(alpha: 0.25),
          width: 1.0,
        ),
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, color: accentColor, size: iconSize),
        ),
      ),
    );
  }

  Future<void> _refreshSystemVoices() async {
    final refresh = ++_voiceRefresh;
    setState(() => _loadingVoices = true);
    try {
      final loader =
          widget.systemVoicesLoader ?? _ttsService.getAvailableSystemVoices;
      final voices = await loader(offlineOnly: false);
      if (mounted && refresh == _voiceRefresh) {
        setState(() => _systemVoices = voices);
      }
    } catch (_) {
      if (mounted && refresh == _voiceRefresh) {
        _notify('voiceStudio.voiceListError'.tr(), isError: true);
      }
    } finally {
      if (mounted && refresh == _voiceRefresh) {
        setState(() => _loadingVoices = false);
      }
    }
  }

  String _sampleFor(String language) => 'voiceStudio.sample_$language'.tr();

  Future<void> _previewVoice(String language, SystemTtsVoice? voice) async {
    if (_testingVoice) {
      setState(() => _stoppingPreview = true);
      await _ttsService.stopPreview();
      return;
    }
    if (_prefsService.current.hapticsEnabled) {
      unawaited(HapticFeedback.selectionClick());
    }
    final custom = _samplePhraseController.text.trim();
    final phrase = custom.isEmpty ? _sampleFor(language) : custom;
    setState(() {
      _testingVoice = true;
    });
    try {
      final played = await _ttsService.previewSystemVoice(
        phrase,
        languageCode: language,
        voice: voice,
      );
      if (!played && !_stoppingPreview) {
        _notify('voiceStudio.testError'.tr(), isError: true);
      }
    } catch (_) {
      if (!_stoppingPreview) {
        _notify('voiceStudio.testError'.tr(), isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _testingVoice = false;
          _stoppingPreview = false;
        });
      }
    }
  }

  Future<void> _openAndroidVoiceData(String language) async {
    final action = await _ttsService.openAndroidInstallTtsData(
      languageCode: language,
    );
    if (action == AndroidTtsDataAction.unavailable) {
      _notify('voiceStudio.androidSettingsUnavailable'.tr(), isError: true);
    } else if (action == AndroidTtsDataAction.settings) {
      _notify('voiceStudio.androidInstallSettingsHint'.tr());
    }
  }

  Future<void> _openAndroidVoiceSettings() async {
    if (!await _ttsService.openAndroidTtsSettings()) {
      _notify('voiceStudio.androidSettingsUnavailable'.tr(), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<UserCustomizationPreferences>(
      valueListenable: _prefsService.notifier,
      builder: (context, prefs, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_showsVoice) ...[
            _buildSystemVoiceCard(prefs),
            _buildSpeechTuningCard(prefs),
          ],
          if (widget.section != VoiceCustomizationSection.voiceAndTest)
            _buildCallAndEditorCard(prefs),
        ],
      ),
    );
  }

  Widget _buildSystemVoiceCard(UserCustomizationPreferences prefs) {
    final readingLanguage = prefs.readingLanguageMode;
    final language = _previewLanguage ??
        (_languageNames.containsKey(readingLanguage) ? readingLanguage : 'tr');
    final name = _languageNames[language]!;
    final matching = _systemVoices.where(
      (voice) => voice.languageCode == language,
    );
    final available = matching
        .where((voice) => !prefs.offlineSystemVoicesOnly || voice.isOffline)
        .toList(growable: false);
    final femaleOffline = matching.any(
      (voice) => voice.isFemale && voice.isOffline,
    );
    SystemTtsVoice? selected;
    for (final voice in available) {
      if (voice.name == prefs.selectedSystemVoiceName &&
          (prefs.selectedSystemVoiceLocale == null ||
              voice.locale == prefs.selectedSystemVoiceLocale)) {
        selected = voice;
        break;
      }
    }
    final previewVoice =
        selected ?? (available.isEmpty ? null : available.first);

    return _voiceSectionCard(
      key: const Key('offline_system_voice_section'),
      icon: Icons.record_voice_over_rounded,
      color: Colors.indigo,
      title: 'voiceStudio.systemVoicesTitle'.tr(),
      subtitle: 'voiceStudio.systemVoicesSubtitle'.tr(),
      trailing: IconButton(
        key: const Key('refresh_system_voices_btn'),
        tooltip: 'voiceStudio.refreshVoices'.tr(),
        onPressed: _loadingVoices ? null : _refreshSystemVoices,
        icon: _loadingVoices
            ? const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.refresh),
      ),
      children: [
        _languageChips(
          label: 'voiceStudio.readingLanguage'.tr(),
          keyPrefix: 'reading_lang',
          selectedLanguage: readingLanguage,
          allowAuto: true,
          onSelected: (value) {
            setState(() {
              _previewLanguage = null;
            });
            unawaited(_updatePrefs(prefs.copyWith(readingLanguageMode: value)));
          },
        ),
        const SizedBox(height: 12),
        _languageChips(
          label: 'voiceStudio.previewLanguage'.tr(),
          keyPrefix: 'preview_lang',
          selectedLanguage: language,
          onSelected: (value) => setState(() {
            _previewLanguage = value;
          }),
        ),
        const SizedBox(height: 6),
        if (!_loadingVoices)
          Text(
            (femaleOffline
                    ? 'voiceStudio.femaleOfflineAvailable'
                    : 'voiceStudio.femaleOfflineUnavailable')
                .tr(args: [name]),
            key: const Key('offline_female_availability'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        SwitchListTile(
          key: const Key('offline_system_voices_only_switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text('voiceStudio.offlineOnlyToggle'.tr()),
          value: prefs.offlineSystemVoicesOnly,
          onChanged: _testingVoice
              ? null
              : (value) => _updatePrefs(
                    prefs.copyWith(offlineSystemVoicesOnly: value),
                  ),
        ),
        _neumorphicCard(
          key: const Key('pick_system_voice_tile'),
          child: SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const Key('pick_system_voice_btn'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.pinkAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _loadingVoices || _testingVoice || available.isEmpty
                  ? null
                  : () => _pickSystemVoice(
                        languageName: name,
                        voices: available,
                        selected: selected,
                      ),
              child: Text(
                selected == null
                    ? 'voiceStudio.chooseLanguageVoice'.tr(args: [name])
                    : selected.name,
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              key: const Key('install_android_tts_data_btn'),
              onPressed: () => _openAndroidVoiceData(language),
              icon: const Icon(Icons.download_for_offline_outlined),
              label: Text('voiceStudio.androidInstallData'.tr(args: [name])),
            ),
            OutlinedButton.icon(
              key: const Key('open_android_tts_settings_btn'),
              onPressed: _openAndroidVoiceSettings,
              icon: const Icon(Icons.settings_voice_outlined),
              label: Text('voiceStudio.androidTtsSettings'.tr()),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          'voiceStudio.androidChooseLanguageHint'.tr(args: [name]),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        _readerTextField(
          key: const Key('live_test_custom_phrase'),
          controller: _samplePhraseController,
          labelText: 'voiceStudio.testPhraseHint'.tr(),
          hintText: _sampleFor(language),
          textDirection:
              language == 'ar' ? ui.TextDirection.rtl : ui.TextDirection.ltr,
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            key: const Key('live_test_voice_button'),
            onPressed: _stoppingPreview || (_loadingVoices && !_testingVoice)
                ? null
                : () => _previewVoice(language, previewVoice),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.pinkAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _testingVoice ? Icons.stop_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                ),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    _testingVoice
                        ? 'note.recordStop'.tr()
                        : 'voiceStudio.testVoice'.tr(args: [name]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _languageChips({
    required String label,
    required String keyPrefix,
    required String selectedLanguage,
    required ValueChanged<String> onSelected,
    bool allowAuto = false,
  }) {
    final languages = {
      if (allowAuto) 'auto': 'voiceStudio.autoBest'.tr(),
      ..._languageNames,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final entry in languages.entries)
              ChoiceChip(
                key: Key('${keyPrefix}_${entry.key}'),
                label: Text(entry.value),
                selected: selectedLanguage == entry.key,
                onSelected: _testingVoice ? null : (_) => onSelected(entry.key),
              ),
          ],
        ),
      ],
    );
  }

  Future<void> _pickSystemVoice({
    required String languageName,
    required List<SystemTtsVoice> voices,
    required SystemTtsVoice? selected,
  }) async {
    final choice = await showModalBottomSheet<SystemTtsVoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.60,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'voiceStudio.chooseLanguageVoice'.tr(args: [languageName]),
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView(
                  children: [
                    if (selected != null)
                      ListTile(
                        key: const Key('auto_system_voice_tile'),
                        leading: const Icon(Icons.autorenew),
                        title: Text('voiceStudio.autoBest'.tr()),
                        onTap: () async {
                          await _updatePrefs(
                            _prefsService.current.copyWith(
                              clearSelectedSystemVoice: true,
                            ),
                          );
                          if (sheetContext.mounted) Navigator.pop(sheetContext);
                        },
                      ),
                    for (final voice in voices)
                      ListTile(
                        key: ValueKey('system_voice_${voice.name}'),
                        leading: Icon(
                          voice.isOffline
                              ? Icons.offline_pin_outlined
                              : Icons.cloud_outlined,
                        ),
                        title: Text(voice.name),
                        subtitle: Text(
                          [
                            voice.locale,
                            (voice.isOffline
                                    ? 'voiceStudio.offlineVoice'
                                    : 'voiceStudio.onlineVoice')
                                .tr(),
                            if (voice.isFemale) 'voiceStudio.femaleBadge'.tr(),
                          ].join(' · '),
                        ),
                        trailing: voice == selected
                            ? const Icon(Icons.check_circle_outline)
                            : null,
                        onTap: () => Navigator.pop(sheetContext, voice),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    await _updatePrefs(
      _prefsService.current.copyWith(
        selectedSystemVoiceName: choice.name,
        selectedSystemVoiceLocale: choice.locale,
      ),
    );
  }

  Widget _buildSpeechTuningCard(UserCustomizationPreferences prefs) {
    return _voiceSectionCard(
      key: const Key('speech_tuning_section'),
      icon: Icons.tune_rounded,
      color: Colors.deepPurple,
      title: 'voiceStudio.tuningTitle'.tr(),
      subtitle: 'voiceStudio.tuningSubtitle'.tr(),
      children: [
        // Speech Speed Slider
        _sliderRow(
          label: 'voiceStudio.speed'.tr(),
          valueText: '${prefs.speechSpeed.toStringAsFixed(2)}x',
          sliderKey: const Key('voice_speed_slider'),
          value: prefs.speechSpeed,
          min: 0.6,
          max: 1.6,
          divisions: 10,
          onChanged: (v) => _updatePrefs(prefs.copyWith(speechSpeed: v)),
        ),

        _sliderRow(
          label: 'voiceStudio.pitch'.tr(),
          valueText: prefs.speechPitch.toStringAsFixed(2),
          sliderKey: const Key('voice_pitch_slider'),
          value: prefs.speechPitch,
          min: 0.7,
          max: 1.4,
          divisions: 7,
          onChanged: (v) => _updatePrefs(prefs.copyWith(speechPitch: v)),
        ),

        // Speech Volume Slider
        _sliderRow(
          label: 'voiceStudio.volume'.tr(),
          valueText: '${(prefs.speechVolume * 100).round()}%',
          sliderKey: const Key('voice_volume_slider'),
          value: prefs.speechVolume,
          min: 0.2,
          max: 1.0,
          divisions: 8,
          onChanged: (v) => _updatePrefs(prefs.copyWith(speechVolume: v)),
        ),

        const SizedBox(height: 8),

        // Auto Repeat Count Chips
        Text(
          'voiceStudio.autoRepeatCount'.tr(),
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: const <int>[1, 2, 3].map((count) {
            return ChoiceChip(
              key: Key('repeat_count_$count'),
              label: Text('${count}x', style: const TextStyle(fontSize: 12)),
              selected: prefs.autoRepeatCount == count,
              onSelected: (_) =>
                  _updatePrefs(prefs.copyWith(autoRepeatCount: count)),
            );
          }).toList(),
        ),
        const SizedBox(height: 8),

        // Greeting & Farewell Toggle + Custom Text Inputs
        SwitchListTile(
          key: const Key('speak_greeting_switch'),
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(
            'voiceStudio.speakGreeting'.tr(),
            style: const TextStyle(fontSize: 13),
          ),
          value: prefs.speakGreetingEnabled,
          onChanged: (v) =>
              _updatePrefs(prefs.copyWith(speakGreetingEnabled: v)),
        ),
        if (prefs.speakGreetingEnabled) ...[
          const SizedBox(height: 6),
          _readerTextField(
            key: const Key('custom_greeting_field'),
            controller: _greetingController,
            labelText: 'voiceStudio.customGreetingLabel'.tr(),
            hintText: 'voiceStudio.defaultGreeting'.tr(),
          ),
          const SizedBox(height: 8),
          _readerTextField(
            key: const Key('custom_farewell_field'),
            controller: _farewellController,
            labelText: 'voiceStudio.customFarewellLabel'.tr(),
            hintText: 'voiceStudio.defaultFarewell'.tr(),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const Key('save_reader_phrases_btn'),
              onPressed: _saveReaderPhrases,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.pinkAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: Text('voiceStudio.saveReaderPhrases'.tr()),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildCallAndEditorCard(UserCustomizationPreferences prefs) {
    return _neumorphicCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _neumorphicHeaderIcon(
                Icons.settings_suggest_rounded,
                Colors.teal,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  trOrFallback(
                    'voiceStudio.personalizationTitle',
                    'Arama & Editör Kişiselleştirme',
                  ),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Note Text Color Palette Picker + Live Preview
          Row(
            children: [
              _neumorphicHeaderIcon(
                Icons.palette_rounded,
                prefs.noteTextColorPalette.swatch,
                size: 34,
                iconSize: 17,
                radius: 10,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: PremiumLabel(
                  child: Text(
                    trOrFallback('noteColor.title', 'Not Metin Rengi'),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            trOrFallback(
              'noteColor.subtitle',
              'Not kartları, editör ve aktif arama ekranında kullanılacak yazı ve vurgu rengini seçin.',
            ),
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final palette in NoteTextColorPalette.values)
                NeumorphicColorSwatch(
                  buttonKey: Key('note_color_palette_${palette.storageValue}'),
                  color: palette.swatch,
                  selected: prefs.noteTextColorPalette == palette,
                  tooltip: trOrFallback(
                    palette.labelKey,
                    palette.fallbackLabel,
                  ),
                  onTap: () {
                    if (prefs.hapticsEnabled) {
                      HapticFeedback.selectionClick();
                    }
                    _updatePrefs(prefs.copyWith(noteTextColorPalette: palette));
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          InteractiveNoteContent(
            key: const Key('note_color_live_preview'),
            content: trOrFallback(
              'noteColor.previewSample',
              '☐ Örnek görev maddesi\nMetin notunuz seçtiğiniz renkte görünür #not',
            ),
            isDarkSurface: Theme.of(context).brightness == Brightness.dark,
            colorPalette: prefs.noteTextColorPalette,
            showActionBar: false,
            fontSize: 13,
          ),
          const SizedBox(height: 12),
          PremiumLabel(
            child: Text(
              trOrFallback('noteColor.titleField', 'Yeni not başlığı rengi'),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final palette in NoteTextColorPalette.values)
                NeumorphicColorSwatch(
                  buttonKey: Key('title_color_palette_${palette.storageValue}'),
                  color: palette.swatch,
                  selected: prefs.titleColorPalette == palette,
                  tooltip: trOrFallback(
                    palette.labelKey,
                    palette.fallbackLabel,
                  ),
                  onTap: () =>
                      _updatePrefs(prefs.copyWith(titleColorPalette: palette)),
                ),
            ],
          ),
          const Divider(height: 22),

          SwitchListTile(
            key: const Key('auto_start_reading_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              trOrFallback(
                'voiceStudio.autoStartReading',
                'Aramayı cevaplayınca notu otomatik sesli oku',
              ),
              style: const TextStyle(fontSize: 13),
            ),
            value: prefs.autoStartReadingOnAnswer,
            onChanged: (v) =>
                _updatePrefs(prefs.copyWith(autoStartReadingOnAnswer: v)),
          ),
          SwitchListTile(
            key: const Key('haptics_enabled_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              trOrFallback(
                'voiceStudio.hapticsEnabled',
                'Dokunsal titreşim geri bildirimi',
              ),
              style: const TextStyle(fontSize: 13),
            ),
            value: prefs.hapticsEnabled,
            onChanged: (v) => _updatePrefs(prefs.copyWith(hapticsEnabled: v)),
          ),
          SwitchListTile(
            key: const Key('confirm_exit_call_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              trOrFallback(
                'voiceStudio.confirmExitCall',
                'Arama ekranında geri tuşuna basınca onay sor',
              ),
              style: const TextStyle(fontSize: 13),
            ),
            value: prefs.confirmExitCall,
            onChanged: (v) => _updatePrefs(prefs.copyWith(confirmExitCall: v)),
          ),
          SwitchListTile(
            key: const Key('auto_focus_content_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              trOrFallback(
                'voiceStudio.autoFocusEditor',
                'Yeni not açılınca klavyeyi otomatik göster',
              ),
              style: const TextStyle(fontSize: 13),
            ),
            value: prefs.autoFocusContentOnNewNote,
            onChanged: (v) =>
                _updatePrefs(prefs.copyWith(autoFocusContentOnNewNote: v)),
          ),
          SwitchListTile(
            key: const Key('show_info_banner_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              trOrFallback(
                'voiceStudio.showInfoBanner',
                'Yeni not ekranında ipucu kartını göster',
              ),
              style: const TextStyle(fontSize: 13),
            ),
            value: prefs.showInfoBannerInEditor,
            onChanged: (v) =>
                _updatePrefs(prefs.copyWith(showInfoBannerInEditor: v)),
          ),
          SwitchListTile(
            key: const Key('show_home_info_banner_switch'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: Text(
              trOrFallback(
                'voiceStudio.showHomeInfoBanner',
                'Aktif sekmede bilgilendirme kartlarını her zaman göster',
              ),
              style: const TextStyle(fontSize: 13),
            ),
            value: prefs.showHomeInfoBanner,
            onChanged: (v) =>
                _updatePrefs(prefs.copyWith(showHomeInfoBanner: v)),
          ),

          const Divider(height: 20),

          // Custom Snooze Presets (multi-select)
          Text(
            trOrFallback(
              'voiceStudio.snoozePresetsTitle',
              'Erteleme (Snooze) Süre Butonları',
            ),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: UserCustomizationPreferences.availableSnoozeChoices.map((
              mins,
            ) {
              final selected = prefs.snoozePresets.contains(mins);
              return FilterChip(
                key: Key('snooze_preset_$mins'),
                label: Text(
                  '$mins ${trOrFallback('call.minutes', 'dk')}',
                  style: const TextStyle(fontSize: 12),
                ),
                selected: selected,
                onSelected: (nextVal) {
                  final updated = List<int>.from(prefs.snoozePresets);
                  if (nextVal) {
                    if (!updated.contains(mins)) updated.add(mins);
                  } else if (updated.length > 1) {
                    updated.remove(mins);
                  }
                  _updatePrefs(prefs.copyWith(snoozePresets: updated));
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // Default Caller Persona Picker
          Text(
            trOrFallback(
              'voiceStudio.defaultCallerTitle',
              'Yeni Not Varsayılan Arayan Kişisi',
            ),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: TemplateContacts.all.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final contact = TemplateContacts.all[index];
                final isSelected = prefs.defaultContactId == contact.id;
                return GestureDetector(
                  key: Key('default_caller_${contact.id}'),
                  onTap: () => _updatePrefs(
                    prefs.copyWith(defaultContactId: contact.id),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isSelected
                                ? Colors.pinkAccent
                                : Colors.grey.shade300,
                            width: isSelected ? 2.5 : 1,
                          ),
                        ),
                        child: ClipOval(
                          child: Image.asset(
                            contact.imagePath,
                            fit: BoxFit.cover,
                            cacheWidth: 96,
                            cacheHeight: 96,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: 62,
                        child: Text(
                          trOrFallback(contact.name, contact.id),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w400,
                            color: isSelected
                                ? Colors.pinkAccent
                                : Colors.grey.shade700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              key: const Key('reset_customization_btn'),
              onPressed: () async {
                await _prefsService.resetToDefaults();
                _greetingController.clear();
                _farewellController.clear();
                _notify(
                  trOrFallback(
                    'voiceStudio.resetDone',
                    'Ses ve kişiselleştirme ayarları varsayılana sıfırlandı.',
                  ),
                );
              },
              icon: const Icon(Icons.restart_alt, size: 17),
              label: Text(
                trOrFallback(
                  'voiceStudio.resetDefaults',
                  'Varsayılanlara Sıfırla',
                ),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _readerTextField({
    required Key key,
    required TextEditingController controller,
    required String labelText,
    required String hintText,
    ui.TextDirection? textDirection,
  }) {
    return Neumorphic(
      style: NeumorphicStyle(
        depth: -4,
        intensity: 0.75,
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
        border: NeumorphicBorder(
          color: Colors.grey.shade400,
          width: 1.2,
        ),
      ),
      child: TextField(
        key: key,
        controller: controller,
        minLines: 1,
        maxLines: 3,
        textDirection: textDirection,
        style: const TextStyle(fontSize: 15.5, height: 1.55),
        decoration: InputDecoration(
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 12,
          ),
          labelText: labelText,
          hintText: hintText,
        ),
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required String valueText,
    required Key sliderKey,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13)),
            Text(
              valueText,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.pinkAccent,
              ),
            ),
          ],
        ),
        Slider(
          key: sliderKey,
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          activeColor: Colors.pinkAccent,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
