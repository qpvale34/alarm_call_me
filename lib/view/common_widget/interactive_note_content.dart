import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/interactive_note_parser.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Rich, user-customizable interactive note content renderer inspired by
/// Google Keep / Apple Notes / Notion checklists & smart links.
///
/// Supports:
/// - Tappable checkboxes (`☐` / `☑` / `[ ]` / `[x]`) with live progress bar
/// - Quick inline "+ Görev" item entry (when [onContentChanged] is provided)
/// - Clickable URLs, phone numbers, emails, and `#hashtags`
/// - Generous multi-line display with 1-tap "Devamını gör" / "Daralt" toggle
/// - 1-tap copy-to-clipboard button
class InteractiveNoteContent extends StatefulWidget {
  final String content;
  final bool isDarkSurface;
  final bool isPast;
  final int collapsedMaxBlocks;
  final int collapsedMaxLinesPerBlock;
  final bool initiallyExpanded;
  final bool showContainer;
  final bool showActionBar;
  final bool showAddTask;
  final double fontSize;
  final NoteTextColorPalette? colorPalette;
  final ValueChanged<String>? onContentChanged;
  final ValueChanged<String>? onHashtagTap;
  final Future<bool> Function(Uri uri)? urlLauncher;

  const InteractiveNoteContent({
    super.key,
    required this.content,
    this.isDarkSurface = false,
    this.isPast = false,
    this.collapsedMaxBlocks = 6,
    this.collapsedMaxLinesPerBlock = 5,
    this.initiallyExpanded = false,
    this.showContainer = true,
    this.showActionBar = true,
    this.showAddTask = true,
    this.fontSize = 14.0,
    this.colorPalette,
    this.onContentChanged,
    this.onHashtagTap,
    this.urlLauncher,
  });

  /// Canonical default turquoise palette constants kept for backwards compatibility.
  static const Color lightTurquoiseText = Color(0xFF007B83);
  static const Color lightTurquoiseAccent = Color(0xFF00ACC1);
  static const Color lightTurquoiseBorder = Color(0xFF80DEEA);
  static const Color lightTurquoiseBg = Color(0xFFE0F7FA);

  static const Color darkTurquoiseText = Color(0xFF4DD0E1);
  static const Color darkTurquoiseAccent = Color(0xFF26C6DA);
  static const Color darkTurquoiseBorder = Color(0xFF00838F);
  static const Color darkTurquoiseBg = Color(0xFF0F2F36);

  @override
  State<InteractiveNoteContent> createState() => _InteractiveNoteContentState();
}

class _InteractiveNoteContentState extends State<InteractiveNoteContent> {
  late bool _expanded;
  bool _addingTask = false;
  final TextEditingController _quickTaskController = TextEditingController();
  final FocusNode _quickTaskFocusNode = FocusNode();
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];
  int _recognizerCursor = 0;
  late List<NoteBlock> _blocks;
  late NoteChecklistStats _checklistStats;
  final _inlineTokens = <String, List<NoteInlineToken>>{};

  void _parseContent() {
    _disposeRecognizers();
    _blocks = InteractiveNoteParser.parseBlocks(widget.content);
    _checklistStats = InteractiveNoteParser.checklistStatsForBlocks(_blocks);
    _inlineTokens.clear();
  }

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _parseContent();
  }

  @override
  void didUpdateWidget(covariant InteractiveNoteContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.content != widget.content) {
      _parseContent();
    }
    if (oldWidget.initiallyExpanded != widget.initiallyExpanded) {
      _expanded = widget.initiallyExpanded;
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    _quickTaskController.dispose();
    _quickTaskFocusNode.dispose();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  NoteTextColorPalette _activePalette = NoteTextColorPalette.turquoise;

  Color get _textColor {
    if (widget.isDarkSurface) {
      return widget.isPast
          ? _activePalette.darkText.withValues(alpha: 0.72)
          : _activePalette.darkText;
    }
    return widget.isPast
        ? _activePalette.lightText.withValues(alpha: 0.72)
        : _activePalette.lightText;
  }

  Color get _accentColor => widget.isDarkSurface
      ? _activePalette.darkAccent
      : _activePalette.lightAccent;

  Color get _hashtagTextColor => widget.isDarkSurface
      ? _activePalette.darkHashtagText
      : _activePalette.lightHashtagText;

  Color get _completedTextColor => _textColor.withValues(alpha: 0.50);

  Color get _surfaceBgColor => widget.isDarkSurface
      ? _activePalette.darkBg.withValues(alpha: 0.55)
      : _activePalette.lightBg.withValues(alpha: 0.52);

  Color get _surfaceBorderColor => widget.isDarkSurface
      ? _activePalette.darkBorder.withValues(alpha: 0.55)
      : _activePalette.lightBorder.withValues(alpha: 0.75);

  Future<void> _launchEntity(String rawUri) async {
    final uri = Uri.tryParse(rawUri);
    if (uri == null) return;
    HapticFeedback.selectionClick();
    try {
      if (widget.urlLauncher != null) {
        await widget.urlLauncher!(uri);
      } else {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            trOrFallback('call.linkOpenError', 'Link açılamadı'),
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _toggleChecklist(NoteBlock block) {
    final callback = widget.onContentChanged;
    if (callback == null) return;
    HapticFeedback.selectionClick();
    final updated = InteractiveNoteParser.toggleChecklistLine(
      widget.content,
      block.lineIndex,
    );
    if (updated != widget.content) {
      callback(updated);
    }
  }

  void _submitQuickTask() {
    final callback = widget.onContentChanged;
    final text = _quickTaskController.text.trim();
    if (callback == null || text.isEmpty) {
      setState(() => _addingTask = false);
      return;
    }
    HapticFeedback.lightImpact();
    final updated = InteractiveNoteParser.appendChecklistItem(
      widget.content,
      text,
    );
    _quickTaskController.clear();
    setState(() => _addingTask = false);
    callback(updated);
  }

  Future<void> _copyContent() async {
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: widget.content));
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          trOrFallback('noteInteractive.copied', 'Not içeriği kopyalandı'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  bool _needsExpansion(List<NoteBlock> blocks) {
    if (blocks.length > widget.collapsedMaxBlocks) return true;
    final totalChars = blocks.fold<int>(0, (sum, b) => sum + b.text.length);
    return totalChars > 240;
  }

  @override
  Widget build(BuildContext context) {
    final explicit = widget.colorPalette;
    if (explicit != null) {
      return _buildWithPalette(context, explicit);
    }
    return ValueListenableBuilder<UserCustomizationPreferences>(
      valueListenable: VoiceCustomizationService().notifier,
      builder: (context, prefs, _) =>
          _buildWithPalette(context, prefs.noteTextColorPalette),
    );
  }

  Widget _buildWithPalette(
    BuildContext context,
    NoteTextColorPalette palette,
  ) {
    _activePalette = palette;
    _recognizerCursor = 0;

    final blocks = _blocks;
    if (blocks.isEmpty) return const SizedBox.shrink();

    final stats = _checklistStats;
    final canExpand = _needsExpansion(blocks);
    final visibleBlocks = (_expanded || !canExpand)
        ? blocks
        : blocks.take(widget.collapsedMaxBlocks).toList(growable: false);
    final hiddenCount = blocks.length - visibleBlocks.length;

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (stats.hasChecklist) ...[
          _buildChecklistHeader(stats),
          const SizedBox(height: 8),
        ],
        for (var i = 0; i < visibleBlocks.length; i++) ...[
          _buildBlock(visibleBlocks[i]),
          if (i < visibleBlocks.length - 1) const SizedBox(height: 5),
        ],
        if (widget.showAddTask &&
            _addingTask &&
            widget.onContentChanged != null) ...[
          const SizedBox(height: 8),
          _buildQuickTaskComposer(),
        ],
        if (widget.showActionBar &&
            (canExpand ||
                widget.onContentChanged != null ||
                widget.showContainer)) ...[
          const SizedBox(height: 8),
          _buildFooterBar(
            canExpand: canExpand,
            hiddenCount: hiddenCount,
          ),
        ],
      ],
    );

    if (!widget.showContainer) {
      return body;
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _surfaceBgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _surfaceBorderColor, width: 1.0),
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: 3.5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _accentColor,
                borderRadius: const BorderRadiusDirectional.only(
                  topStart: Radius.circular(11),
                  bottomStart: Radius.circular(11),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 3.5),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
              child: body,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildChecklistHeader(NoteChecklistStats stats) {
    final progressColor =
        stats.isAllCompleted ? Colors.teal.shade600 : _accentColor;
    final label = trOrFallback(
      'noteInteractive.checklistProgress',
      '{done}/{total} tamamlandı',
    )
        .replaceAll('{done}', '${stats.completed}')
        .replaceAll('{total}', '${stats.total}');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              stats.isAllCompleted
                  ? Icons.task_alt_rounded
                  : Icons.checklist_rounded,
              size: 14,
              color: progressColor,
            ),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: progressColor,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${(stats.progress * 100).round()}%',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: progressColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: stats.progress,
            minHeight: 4,
            backgroundColor: _accentColor.withValues(alpha: 0.16),
            valueColor: AlwaysStoppedAnimation<Color>(progressColor),
          ),
        ),
      ],
    );
  }

  Widget _buildBlock(NoteBlock block) {
    switch (block.type) {
      case NoteBlockType.checklist:
        return _buildChecklistRow(block);
      case NoteBlockType.heading:
        return _buildInlineText(
          block.text,
          baseStyle: TextStyle(
            fontSize: widget.fontSize + (block.headingLevel == 1 ? 2.0 : 1.0),
            fontWeight: FontWeight.w700,
            color: _textColor,
            height: 1.38,
          ),
          maxLines: _expanded ? null : 2,
        );
      case NoteBlockType.bullet:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: _accentColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Expanded(
              child: _buildInlineText(
                block.text,
                baseStyle: TextStyle(
                  fontSize: widget.fontSize,
                  color: _textColor,
                  height: 1.45,
                ),
                maxLines: _expanded ? null : widget.collapsedMaxLinesPerBlock,
              ),
            ),
          ],
        );
      case NoteBlockType.paragraph:
        return _buildInlineText(
          block.text,
          baseStyle: TextStyle(
            fontSize: widget.fontSize,
            color: _textColor,
            height: 1.48,
          ),
          maxLines: _expanded ? null : widget.collapsedMaxLinesPerBlock,
        );
    }
  }

  Widget _buildChecklistRow(NoteBlock block) {
    final isInteractive = widget.onContentChanged != null;
    final textStyle = TextStyle(
      fontSize: widget.fontSize,
      height: 1.4,
      color: block.isChecked ? _completedTextColor : _textColor,
      decoration: block.isChecked ? TextDecoration.lineThrough : null,
      decorationColor: _completedTextColor,
    );

    return GestureDetector(
      key: ValueKey('note_check_line_${block.lineIndex}'),
      behavior: HitTestBehavior.opaque,
      onTap: isInteractive ? () => _toggleChecklist(block) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1.5, right: 8),
              child: Container(
                width: 19,
                height: 19,
                decoration: BoxDecoration(
                  color: block.isChecked ? _accentColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: block.isChecked
                        ? _accentColor
                        : _accentColor.withValues(alpha: 0.78),
                    width: 1.7,
                  ),
                ),
                child: block.isChecked
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      )
                    : null,
              ),
            ),
            Expanded(
              child: _buildInlineText(
                block.text,
                baseStyle: textStyle,
                maxLines: _expanded ? null : 3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineText(
    String text, {
    required TextStyle baseStyle,
    int? maxLines,
  }) {
    final tokens = _inlineTokens.putIfAbsent(
      text,
      () => InteractiveNoteParser.parseInlineTokens(text),
    );
    final hasSpecialTokens =
        tokens.any((token) => token.type != NoteInlineTokenType.plain);

    // Fast path: plain text renders as standard Text so text semantics and
    // widget tests (`find.text(...)`) work cleanly with zero overhead.
    if (!hasSpecialTokens) {
      return Text(
        text,
        style: baseStyle,
        maxLines: maxLines,
        overflow: maxLines != null ? TextOverflow.ellipsis : null,
      );
    }

    final spans = <InlineSpan>[];
    for (final token in tokens) {
      switch (token.type) {
        case NoteInlineTokenType.plain:
          spans.add(TextSpan(text: token.text, style: baseStyle));
          break;
        case NoteInlineTokenType.url:
        case NoteInlineTokenType.email:
        case NoteInlineTokenType.phone:
          final target = token.launchValue;
          final TapGestureRecognizer recognizer;
          if (_recognizerCursor < _recognizers.length) {
            recognizer = _recognizers[_recognizerCursor];
          } else {
            recognizer = TapGestureRecognizer();
            _recognizers.add(recognizer);
          }
          _recognizerCursor++;
          recognizer.onTap =
              target == null ? null : () => _launchEntity(target);
          spans.add(
            TextSpan(
              text: token.text,
              recognizer: recognizer,
              style: baseStyle.copyWith(
                color: _hashtagTextColor,
                fontWeight: FontWeight.w600,
                decoration: TextDecoration.underline,
                decorationColor: _accentColor,
              ),
            ),
          );
          break;
        case NoteInlineTokenType.hashtag:
          spans.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  if (widget.onHashtagTap != null) {
                    widget.onHashtagTap!(token.text);
                  } else {
                    Clipboard.setData(ClipboardData(text: token.text));
                    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                      SnackBar(
                        content: Text(token.text),
                        duration: const Duration(seconds: 1),
                      ),
                    );
                  }
                },
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: _accentColor.withValues(
                      alpha: widget.isDarkSurface ? 0.24 : 0.14,
                    ),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _accentColor.withValues(alpha: 0.45),
                      width: 0.8,
                    ),
                  ),
                  child: Text(
                    token.text,
                    style: TextStyle(
                      fontSize: (baseStyle.fontSize ?? 14) - 1.5,
                      fontWeight: FontWeight.w700,
                      color: _hashtagTextColor,
                    ),
                  ),
                ),
              ),
            ),
          );
          break;
      }
    }

    return Text.rich(
      TextSpan(children: spans),
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.ellipsis : TextOverflow.clip,
    );
  }

  Widget _buildQuickTaskComposer() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('interactive_quick_task_field'),
            controller: _quickTaskController,
            focusNode: _quickTaskFocusNode,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submitQuickTask(),
            style: TextStyle(
              fontSize: 13,
              color: _textColor,
            ),
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 7,
              ),
              hintText: trOrFallback(
                'noteInteractive.quickTaskHint',
                'Yeni görev maddesi yaz...',
              ),
              hintStyle: TextStyle(
                fontSize: 12.5,
                color: _textColor.withValues(alpha: 0.5),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _surfaceBorderColor),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: BorderSide(color: _accentColor, width: 1.4),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        IconButton(
          key: const Key('interactive_quick_task_submit'),
          onPressed: _submitQuickTask,
          icon: Icon(Icons.check_circle_rounded, color: _accentColor, size: 22),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
        IconButton(
          onPressed: () {
            _quickTaskController.clear();
            setState(() => _addingTask = false);
          },
          icon: Icon(
            Icons.close_rounded,
            color: _textColor.withValues(alpha: 0.65),
            size: 18,
          ),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
        ),
      ],
    );
  }

  Widget _buildFooterBar({
    required bool canExpand,
    required int hiddenCount,
  }) {
    final expandLabel = _expanded
        ? trOrFallback('noteInteractive.showLess', 'Daralt')
        : (hiddenCount > 0
            ? trOrFallback(
                'noteInteractive.showMoreLines',
                'Devamını gör (+{count})',
              ).replaceAll('{count}', '$hiddenCount')
            : trOrFallback('noteInteractive.showMore', 'Devamını gör'));

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (canExpand)
          InkWell(
            key: const Key('interactive_note_expand_btn'),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _expanded = !_expanded);
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 16,
                    color: _accentColor,
                  ),
                  const SizedBox(width: 2),
                  Flexible(
                    child: Text(
                      expandLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: _accentColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (widget.showAddTask &&
            widget.onContentChanged != null &&
            !_addingTask)
          InkWell(
            key: const Key('interactive_note_add_task_btn'),
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                _expanded = true;
                _addingTask = true;
              });
            },
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.add_task_rounded,
                    size: 14,
                    color: _accentColor,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    trOrFallback('noteInteractive.addTask', '+ Görev'),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _accentColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        InkWell(
          key: const Key('interactive_note_copy_btn'),
          onTap: _copyContent,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.copy_rounded,
                  size: 13,
                  color: _textColor.withValues(alpha: 0.75),
                ),
                const SizedBox(width: 3),
                Text(
                  trOrFallback('noteInteractive.copy', 'Kopyala'),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _textColor.withValues(alpha: 0.78),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
