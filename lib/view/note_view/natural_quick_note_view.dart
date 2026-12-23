import 'package:clock_analog/view/common_widget/premium_badge.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';

import 'dart:async';

import 'package:flutter/services.dart';

import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/chrono_turkish_parser.dart';
import 'package:clock_analog/utils/interactive_note_parser.dart';
import 'package:clock_analog/view/note_view/alarm_conflict_notice.dart';
import 'package:clock_analog/view/note_view/note_delivery_switch.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Fast, single-surface natural-language note capture.
class NaturalQuickNoteView extends StatefulWidget {
  final String? initialText;
  final List<String> initialImagePaths;
  final PremiumService? premiumService;
  final VoidCallback? onDeleted;

  const NaturalQuickNoteView({
    super.key,
    this.initialText,
    this.initialImagePaths = const [],
    this.premiumService,
    this.onDeleted,
  });

  @override
  State<NaturalQuickNoteView> createState() => _NaturalQuickNoteGateState();
}

class _NaturalQuickNoteGateState extends State<NaturalQuickNoteView> {
  @override
  Widget build(BuildContext context) => PremiumFeatureGate(
    service: widget.premiumService,
    builder: (_) => _NaturalQuickNoteContent(
      initialText: widget.initialText,
      initialImagePaths: widget.initialImagePaths,
      onDeleted: widget.onDeleted,
    ),
  );
}

class _NaturalQuickNoteContent extends StatefulWidget {
  const _NaturalQuickNoteContent({
    this.initialText,
    required this.initialImagePaths,
    this.onDeleted,
  });
  final String? initialText;
  final List<String> initialImagePaths;
  final VoidCallback? onDeleted;
  @override
  State<_NaturalQuickNoteContent> createState() => _NaturalQuickNoteViewState();
}

class _NaturalQuickNoteViewState extends State<_NaturalQuickNoteContent> {
  bool _showHint = false;
  final _textController = TextEditingController();
  bool _dictating = false;

  Future<void> _dictate() async {
    if (_dictating) return;
    final previous = _textController.value;
    setState(() => _dictating = true);
    try {
      final words = await const MethodChannel('com.notecaller.app/widget')
          .invokeMethod<String>('dictate', context.locale.languageCode);
      if (!mounted ||
          words == null ||
          words.trim().isEmpty ||
          previous.text != _textController.text) {
        return;
      }
      final selection = previous.selection;
      final start = selection.isValid ? selection.start : previous.text.length;
      final end = selection.isValid ? selection.end : start;
      final prefix = start > 0 && previous.text[start - 1].trim().isNotEmpty
          ? ' '
          : '';
      final suffix =
          end < previous.text.length && previous.text[end].trim().isNotEmpty
          ? ' '
          : '';
      final insertion = '$prefix${words.trim()}$suffix';
      final value = previous.text.replaceRange(start, end, insertion);
      _textController.value = TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: start + insertion.length),
      );
      _parseDebounce?.cancel();
      setState(() => _setParsed(value));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('quickNote.speechUnavailable'.tr())),
        );
      }
    } finally {
      if (mounted) setState(() => _dictating = false);
    }
  }

  NoteDeliveryMode _delivery = NoteDeliveryMode.call;
  NoteTextColorPalette _palette = NoteTextColorPalette.turquoise;
  bool _saving = false;
  ChronoParsingResult? _parsed;
  DateTime? _effectiveAlarmTime;
  String? _parsedRaw;
  Timer? _parseDebounce;
  late final List<String> _imagePaths;
  TimeOfDay? _defaultTime;

  (int, int) get _parserDefaultTime {
    final time = _defaultTime ?? QuickNotePreferences.initialTime;
    return (time.hour, time.minute);
  }

  @override
  void initState() {
    super.initState();
    _palette = VoiceCustomizationService().current.noteTextColorPalette;
    _imagePaths = widget.initialImagePaths.toSet().toList();
    final initialText = widget.initialText ?? '';
    _textController.value = TextEditingValue(
      text: initialText,
      selection: TextSelection.collapsed(offset: initialText.length),
    );
    _setParsed(initialText);
    unawaited(_loadDefaultTime());
  }

  Future<void> _loadDefaultTime() async {
    final time = await QuickNotePreferences.load();
    if (!mounted) return;
    setState(() {
      _defaultTime = time;
      _setParsed(_textController.text);
    });
  }

  ChronoParsingResult? _parseDraft(String text) => text.trim().isEmpty
      ? null
      : ChronoTurkishParser(text, defaultTime: _parserDefaultTime).parse();

  DateTime _nextDailyReminder() =>
      ChronoTurkishParser.nextDailyReminder(time: _parserDefaultTime);

  void _setParsed(String text) {
    final raw = text.trim();
    final parsed = _parseDraft(raw);
    _parsed = parsed;
    _parsedRaw = raw;
    _effectiveAlarmTime = parsed == null
        ? null
        : parsed.date ?? _nextDailyReminder();
  }

  String? _repeatPreview(ChronoParsingResult parsed, BuildContext context) {
    final repeatDays = parsed.repeatDays;
    if (RepeatUtils.isDaily(repeatDays)) {
      return 'quickNote.repeatDaily'.tr();
    }
    if (RepeatUtils.isMonthly(repeatDays)) {
      return '${'quickNote.repeatMonthly'.tr()} ${parsed.monthlyDay}';
    }
    if (RepeatUtils.isWeekly(repeatDays)) {
      final locale = Localizations.localeOf(context).toString();
      final names = RepeatUtils.normalizeRepeatDays(repeatDays)
          .map(
            (day) => DateFormat.EEEE(locale).format(DateTime(2024, 1, day + 1)),
          )
          .join(', ');
      return '${'quickNote.repeatWeekly'.tr()} $names';
    }
    return null;
  }

  String _reviewReason(ChronoParsingResult parsed) {
    final reason = parsed.reason;
    if (reason == null) return 'quickNote.review'.tr();
    return reason.startsWith('quickNote.') ? reason.tr() : reason;
  }

  @override
  void dispose() {
    _parseDebounce?.cancel();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _confirmAndDiscard() async {
    if (_textController.text.trim().isEmpty && _imagePaths.isEmpty) {
      widget.onDeleted?.call();
      Navigator.of(context).pop();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('note.discardDraftTitle'.tr()),
        content: Text('note.discardDraftConfirm'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('picker.cancel'.tr()),
          ),
          TextButton(
            key: const Key('natural_quick_note_delete_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
            child: Text('note.delete'.tr()),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      widget.onDeleted?.call();
      Navigator.of(context).pop();
    }
  }

  List<int>? _repeatDaysFor(ChronoParsingResult parsed) =>
      parsed.repeatDays ??
      (parsed.status == ParseStatus.plain || parsed.isDaily
          ? const <int>[RepeatUtils.dailySentinel]
          : null);

  Future<void> _save() async {
    final raw = _textController.text.trim();
    if ((raw.isEmpty && _imagePaths.isEmpty) || _saving) return;
    // Save always parses current controller text synchronously, even if the
    // debounced preview has not caught up yet.
    final parsed =
        _parseDraft(raw) ??
        ChronoTurkishParser('quickNote.imageOnlyFallback'.tr()).parse();
    if (parsed.status == ParseStatus.review) return;
    final alarmTime = raw == _parsedRaw && _effectiveAlarmTime != null
        ? _effectiveAlarmTime!
        : parsed.date ?? _nextDailyReminder();
    setState(() => _saving = true);
    final content = parsed.status == ParseStatus.scheduled
        ? parsed.cleanContent
        : raw;
    final titleSource = content
        .replaceAll(RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false), '')
        .trim();
    final title = titleSource.isEmpty
        ? (raw.isEmpty ? 'quickNote.imageNoteTitle'.tr() : raw)
        : ChronoTurkishParser(titleSource).parse().derivedTitle;
    final repeatDays = _repeatDaysFor(parsed);
    final links = InteractiveNoteParser.parseInlineTokens(content)
        .where((token) => token.type == NoteInlineTokenType.url)
        .map((token) => token.launchValue!)
        .toSet()
        .toList();
    final note = await context.read<NoteCubit>().createNote(
      title: title,
      textContent: raw.isEmpty ? null : (content.isEmpty ? raw : content),
      links: links,
      contactId: 'assistant',
      contactName: 'contact.assistant'.tr(),
      alarmTime: alarmTime,
      repeatDays: repeatDays,
      monthlyDay: parsed.monthlyDay,
      deliveryMode: _delivery,
      colorPalette: _palette.storageValue,
      imagePaths: _imagePaths,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (note != null) {
      Navigator.pop(context, note);
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('quickNote.saveError'.tr())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark ? _palette.darkBg : _palette.lightBg;
    final accent = dark ? _palette.darkAccent : _palette.lightAccent;
    final actionAccent = dark
        ? NoteTextColorPalette.rose.darkAccent
        : NoteTextColorPalette.rose.lightAccent;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final actionStyle = NeumorphicStyle(
      depth: 2,
      color: surface,
      boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
    );
    final repeatPreview = _parsed == null
        ? null
        : _repeatPreview(_parsed!, context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Neumorphic(
          style: NeumorphicStyle(
            depth: 8,
            intensity: 0.75,
            color: surface,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(26)),
          ),
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(26),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
              children: [
                Row(
                  children: [
                    const SizedBox(
                      key: Key('quick_note_speed'),
                      child: Icon(
                        Icons.speed_rounded,
                        color: Colors.pinkAccent,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'quickNote.title'.tr(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    const PremiumBadge(),
                    const SizedBox(width: 4),
                    Semantics(
                      expanded: _showHint,
                      child: IconButton(
                        key: const Key('natural_quick_note_hint_toggle'),
                        onPressed: () => setState(() => _showHint = !_showHint),
                        tooltip: _showHint
                            ? 'quickNote.hideHint'.tr()
                            : 'quickNote.showHint'.tr(),
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          _showHint
                              ? Icons.info_rounded
                              : Icons.info_outline_rounded,
                          color: _showHint ? Colors.pinkAccent : null,
                          size: 22,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('natural_quick_note_delete_btn'),
                      padding: const EdgeInsets.all(3),
                      iconSize: 34,
                      constraints: const BoxConstraints.tightFor(
                        width: 40,
                        height: 40,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: _saving ? null : _confirmAndDiscard,
                      tooltip: 'note.delete'.tr(),
                      icon: Neumorphic(
                        key: const Key('natural_quick_note_delete_surface'),
                        style: NeumorphicStyle(
                          depth: _saving ? -1.5 : 3,
                          intensity: 0.75,
                          color: surface,
                          boxShape: const NeumorphicBoxShape.circle(),
                        ),
                        child: SizedBox.square(
                          dimension: 34,
                          child: Icon(
                            Icons.delete_outline_rounded,
                            size: 19,
                            color: _saving
                                ? Colors.red.shade600.withValues(alpha: 0.4)
                                : Colors.red.shade600,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('natural_quick_note_close'),
                      padding: const EdgeInsets.all(5),
                      iconSize: 38,
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.maybePop(context),
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonTooltip,
                      icon: Neumorphic(
                        key: const Key('natural_quick_note_close_surface'),
                        style: NeumorphicStyle(
                          depth: 3,
                          color: surface,
                          boxShape: const NeumorphicBoxShape.circle(),
                        ),
                        child: const SizedBox.square(
                          dimension: 38,
                          child: Icon(Icons.close_rounded, size: 21),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_showHint) ...[
                  const SizedBox(height: 10),
                  Text(
                    'quickNote.hint'.tr(
                      namedArgs: {
                        'time':
                            (_defaultTime ?? QuickNotePreferences.initialTime)
                                .format(context),
                      },
                    ),
                    key: const Key('natural_quick_note_hint'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
                const SizedBox(height: 12),
                if (_imagePaths.isNotEmpty)
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      key: const Key('natural_quick_note_images'),
                      scrollDirection: Axis.horizontal,
                      itemCount: _imagePaths.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, index) => ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          File(_imagePaths[index]),
                          key: Key('natural_quick_note_image_$index'),
                          width: 76,
                          height: 76,
                          cacheWidth:
                              (76 * MediaQuery.devicePixelRatioOf(context))
                                  .ceil(),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            width: 76,
                            height: 76,
                            color: bg,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.broken_image_outlined,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Neumorphic(
                  style: NeumorphicStyle(
                    depth: -4,
                    intensity: 0.75,
                    color: bg,
                    boxShape: NeumorphicBoxShape.roundRect(
                      BorderRadius.circular(18),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: TextField(
                    key: const Key('natural_quick_note_input'),
                    controller: _textController,
                    onChanged: (text) {
                      _parseDebounce?.cancel();
                      setState(() {
                        _parsed = null;
                        _parsedRaw = null;
                        _effectiveAlarmTime = null;
                      });
                      _parseDebounce = Timer(
                        const Duration(milliseconds: 250),
                        () {
                          if (!mounted) return;
                          setState(() => _setParsed(text));
                        },
                      );
                    },
                    autofocus: true,
                    minLines: 4,
                    maxLines: 7,
                    decoration: InputDecoration(
                      hintText: 'quickNote.inputHint'.tr(),
                      suffixIcon: IconButton(
                        key: const Key('quick_note_dictate'),
                        tooltip: 'quickNote.dictateHint'.tr(),
                        onPressed: _dictating ? null : _dictate,
                        icon: Icon(
                          Icons.mic_rounded,
                          color: actionAccent,
                          semanticLabel: 'quickNote.dictate'.tr(),
                        ),
                      ),
                      border: InputBorder.none,
                    ),
                  ),
                ),
                if (_parsed != null) ...[
                  const SizedBox(height: 12),
                  Neumorphic(
                    key: const Key('natural_quick_note_preview'),
                    style: NeumorphicStyle(
                      depth: 3,
                      intensity: 0.65,
                      color: bg,
                      boxShape: NeumorphicBoxShape.roundRect(
                        BorderRadius.circular(16),
                      ),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 9,
                    ),
                    child: Row(
                      children: [
                        Neumorphic(
                          style: NeumorphicStyle(
                            depth: -2,
                            color: bg,
                            boxShape: const NeumorphicBoxShape.circle(),
                          ),
                          padding: const EdgeInsets.all(7),
                          child: Icon(
                            _parsed!.status == ParseStatus.review
                                ? Icons.warning_amber_rounded
                                : Icons.schedule_rounded,
                            color: _parsed!.status == ParseStatus.review
                                ? Colors.orange
                                : accent,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _parsed!.status == ParseStatus.review
                                    ? _reviewReason(_parsed!)
                                    : 'quickNote.preview'.tr(),
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _parsed!.status == ParseStatus.review
                                    ? 'quickNote.reviewHint'.tr()
                                    : [
                                        if (repeatPreview != null)
                                          repeatPreview,
                                        if (_parsed!.isDaily ||
                                            (_parsed!.status ==
                                                    ParseStatus.plain &&
                                                _parsed!.repeatDays == null))
                                          'quickNote.daily'.tr(),
                                        if (_parsed!.assumedTime)
                                          'quickNote.missingTime'.tr(),
                                        if (_effectiveAlarmTime != null)
                                          DateFormat.yMMMd(
                                                Localizations.localeOf(context)
                                                    .toString(),
                                              )
                                              .add_Hm()
                                              .format(_effectiveAlarmTime!),
                                        if (_effectiveAlarmTime == null &&
                                            !_parsed!.hasExplicitDate &&
                                            !_parsed!.isDaily &&
                                            _parsed!.repeatDays == null)
                                          'quickNote.missingDate'.tr(),
                                      ].join(' · '),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Neumorphic(
                  style: actionStyle,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 2,
                  ),
                  child: NoteDeliverySwitch(
                    key: const Key('natural_quick_note_delivery'),
                    mode: _delivery,
                    compact: true,
                    onChanged: (mode) => setState(() => _delivery = mode),
                  ),
                ),
                if (_delivery == NoteDeliveryMode.call &&
                    _parsed != null &&
                    _parsed!.status != ParseStatus.review &&
                    _effectiveAlarmTime != null)
                  AlarmConflictNotice(
                    alarmTime: _effectiveAlarmTime!,
                    repeatDays: _repeatDaysFor(_parsed!),
                    monthlyDay: _parsed!.monthlyDay,
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final palette in NoteTextColorPalette.values)
                      Tooltip(
                        key: Key(
                          'natural_quick_note_color_${palette.storageValue}',
                        ),
                        message: trOrFallback(
                          palette.labelKey,
                          palette.fallbackLabel,
                        ),
                        child: NeumorphicButton(
                          onPressed: () => setState(() => _palette = palette),
                          style: NeumorphicStyle(
                            depth: _palette == palette ? -3 : 3,
                            color: surface,
                            boxShape: const NeumorphicBoxShape.circle(),
                          ),
                          padding: const EdgeInsets.all(7),
                          child: CircleAvatar(
                            radius: 11,
                            backgroundColor: palette.swatch,
                            child: _palette == palette
                                ? const Icon(
                                    Icons.check_rounded,
                                    size: 15,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                NeumorphicButton(
                  key: const Key('natural_quick_note_save'),
                  onPressed:
                      _defaultTime == null ||
                          _saving ||
                          (_textController.text.trim().isEmpty &&
                              _imagePaths.isEmpty)
                      ? null
                      : _save,
                  style: actionStyle,
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 12,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_saving)
                        const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        Icon(Icons.add_alarm_rounded, color: actionAccent),
                      const SizedBox(width: 9),
                      Flexible(
                        child: Text(
                          'quickNote.save'.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
