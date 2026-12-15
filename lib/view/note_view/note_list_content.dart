import 'dart:async';
import 'dart:io';

import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/manual_calendar_insert_service.dart';
import 'package:clock_analog/services/note_share_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/services/trash_preferences.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/widgets/deliberate_swipe_to_delete.dart';
import 'package:clock_analog/view/note_view/widgets/note_attachment_preview.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:shared_preferences/shared_preferences.dart';

class NoteListContent extends StatefulWidget {
  final List<NoteModel> notes;
  final bool isActiveTab;
  final String emptyMessage;
  final String emptyDescription;
  final NoteShareService? shareService;
  final PremiumService? premiumService;

  const NoteListContent({
    super.key,
    required this.notes,
    required this.isActiveTab,
    required this.emptyMessage,
    required this.emptyDescription,
    this.shareService,
    this.premiumService,
  });

  @override
  State<NoteListContent> createState() => _NoteListContentState();
}

class _NoteCardKey extends ValueKey<String> {
  const _NoteCardKey(super.value);
}

class _NoteListContentState extends State<NoteListContent> {
  static const _layoutKey = 'note_list_grid';
  static final _gridLayout = ValueNotifier(false);
  late final Future<SharedPreferences> _preferences;
  static int _layoutRevision = 0;
  final _customization = VoiceCustomizationService();
  late NoteTextColorPalette _defaultPalette;
  late Map<Key, int> _noteIndexes;
  String? _cachedLocale;
  DateFormat? _alarmDateFormat;
  DateFormat? _snoozeTimeFormat;

  List<NoteModel> get notes => widget.notes;
  bool get isActiveTab => widget.isActiveTab;

  Future<void> _deleteWithUndo(NoteModel note) async {
    final cubit = context.read<NoteCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final deleted = await cubit.deleteNote(note.id);
    if (!messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      duration: const Duration(seconds: 8),
      content:
          Text((deleted ? 'recovery.deleted' : 'recovery.deleteFailed').tr()),
      action: deleted && cubit.canUndoDeletion(note.id)
          ? SnackBarAction(
              label: 'recovery.undo'.tr(),
              onPressed: () async {
                var restored = false;
                try {
                  restored = await cubit.restoreTrashedNote(note.id);
                } catch (_) {}
                if (!messenger.mounted) return;
                messenger.showSnackBar(SnackBar(
                    content: Text(
                  (restored
                          ? 'recovery.restored'
                          : cubit.state is NoteMinuteConflict
                              ? 'note.alarmMinuteBusy'
                              : 'recovery.restoreFailed')
                      .tr(),
                )));
              },
            )
          : null,
    ));
  }

  @override
  void initState() {
    super.initState();
    _defaultPalette = _customization.current.noteTextColorPalette;
    _customization.notifier.addListener(_onCustomizationChanged);
    _indexNotes();
    final revision = _layoutRevision;
    _preferences = SharedPreferences.getInstance();
    _preferences.then((preferences) {
      if (revision == _layoutRevision) {
        _gridLayout.value = preferences.getBool(_layoutKey) ?? false;
      }
    });
  }

  @override
  void didUpdateWidget(covariant NoteListContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.notes, notes)) _indexNotes();
  }

  @override
  void dispose() {
    _customization.notifier.removeListener(_onCustomizationChanged);
    super.dispose();
  }

  void _indexNotes() {
    _noteIndexes = {
      for (var index = 0; index < notes.length; index++)
        _NoteCardKey(notes[index].id): index,
    };
  }

  void _onCustomizationChanged() {
    final palette = _customization.current.noteTextColorPalette;
    if (palette != _defaultPalette) setState(() => _defaultPalette = palette);
  }

  Future<void> _setGridLayout(bool value) async {
    _layoutRevision++;
    _gridLayout.value = value;
    await (await _preferences).setBool(_layoutKey, value);
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ValueListenableBuilder<bool>(
        valueListenable: _gridLayout,
        builder: (context, grid, _) => Column(
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildLayoutToggle(
                      context,
                      key: const ValueKey('notes-layout-list'),
                      tooltip: 'note.layoutList'.tr(),
                      isSelected: !grid,
                      selectedIcon: Icons.view_agenda,
                      icon: Icons.view_agenda_outlined,
                      onPressed: () => _setGridLayout(false),
                    ),
                    const SizedBox(width: 6),
                    _buildLayoutToggle(
                      context,
                      key: const ValueKey('notes-layout-grid'),
                      tooltip: 'note.layoutGrid'.tr(),
                      isSelected: grid,
                      selectedIcon: Icons.grid_view_rounded,
                      icon: Icons.grid_view_outlined,
                      onPressed: () => _setGridLayout(true),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child:
                  notes.isEmpty ? _buildEmptyState(context) : _buildNotes(grid),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLayoutToggle(
    BuildContext context, {
    required Key key,
    required String tooltip,
    required bool isSelected,
    required IconData selectedIcon,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: bg,
        boxShadow: isSelected
            ? null
            : [
                BoxShadow(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.36)
                      : Colors.black.withValues(alpha: 0.12),
                  offset: const Offset(2, 2),
                  blurRadius: 4,
                ),
                BoxShadow(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.white.withValues(alpha: 0.75),
                  offset: const Offset(-2, -2),
                  blurRadius: 4,
                ),
              ],
        border: Border.all(
          color: isSelected
              ? Colors.pinkAccent.withValues(alpha: 0.45)
              : (isDark
                  ? Colors.white.withValues(alpha: 0.08)
                  : Colors.black.withValues(alpha: 0.06)),
        ),
      ),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        isSelected: isSelected,
        selectedIcon: Icon(selectedIcon),
        icon: Icon(icon),
        onPressed: onPressed,
      ),
    );
  }

  Widget _buildNotes(bool grid) => LayoutBuilder(
        builder: (context, constraints) {
          final theme = Theme.of(context);
          final colorScheme = theme.colorScheme;
          final textTheme = theme.textTheme;
          final surfaceColor = colorScheme.surface;
          final isDark = theme.brightness == Brightness.dark;
          final screenWidth = MediaQuery.sizeOf(context).width;
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final delegate = SliverChildBuilderDelegate(
            (context, index) => _buildNoteCard(
              context,
              notes[index],
              compact: grid,
              surfaceColor: surfaceColor,
              colorScheme: colorScheme,
              textTheme: textTheme,
              isDark: isDark,
              screenWidth: screenWidth,
              dpr: dpr,
            ),
            childCount: notes.length,
            addAutomaticKeepAlives: false,
            findChildIndexCallback: (key) => _noteIndexes[key],
          );
          return CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(320),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  grid ? 12 : 20,
                  6,
                  grid ? 12 : 20,
                  80,
                ),
                sliver: grid
                    ? SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: constraints.maxWidth >= 900 ? 3 : 2,
                          crossAxisSpacing: 10,
                          mainAxisExtent: 290.0 +
                              (MediaQuery.textScalerOf(context).scale(16) - 16)
                                      .clamp(0.0, double.infinity) *
                                  8,
                        ),
                        delegate: delegate,
                      )
                    : SliverList(delegate: delegate),
              ),
            ],
          );
        },
      );

  NoteTextColorPalette _resolveNotePalette(NoteModel note) {
    if (note.colorPalette != null && note.colorPalette!.trim().isNotEmpty) {
      return NoteTextColorPalette.fromStorage(note.colorPalette);
    }
    return _defaultPalette;
  }

  Widget _buildEmptyState(BuildContext context) {
    final surfaceColor = Theme.of(context).colorScheme.surface;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(12),
        child: Neumorphic(
          key: ValueKey('empty-note-surface-$surfaceColor'),
          style: NeumorphicStyle(
            depth: -4,
            intensity: 0.6,
            color: surfaceColor,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(20)),
          ),
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isActiveTab
                    ? Icons.notifications_active
                    : Icons.notifications_off,
                size: 60,
                color: Colors.pinkAccent.withValues(alpha: 0.5),
              ),
              const SizedBox(height: 16),
              Text(
                widget.emptyMessage,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.8),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.emptyDescription,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.6),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoteCard(
    BuildContext context,
    NoteModel note, {
    bool compact = false,
    required Color surfaceColor,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required bool isDark,
    required double screenWidth,
    required double dpr,
  }) {
    final card = _buildNoteCardBody(
      context,
      note,
      compact: compact,
      surfaceColor: surfaceColor,
      colorScheme: colorScheme,
      textTheme: textTheme,
      isDark: isDark,
      screenWidth: screenWidth,
      dpr: dpr,
    );
    return DragTarget<String>(
      key: _NoteCardKey(note.id),
      onWillAcceptWithDetails: (details) => details.data != note.id,
      onAcceptWithDetails: (details) {
        context.read<NoteCubit>().reorderNotes(details.data, note.id);
      },
      builder: (context, candidates, rejected) => LongPressDraggable<String>(
        data: note.id,
        onDragStarted: () => HapticFeedback.mediumImpact(),
        feedback: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            width: 220,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                note.title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: card),
        child: card,
      ),
    );
  }

  Widget _buildNoteCardBody(
    BuildContext context,
    NoteModel note, {
    bool compact = false,
    required Color surfaceColor,
    required ColorScheme colorScheme,
    required TextTheme textTheme,
    required bool isDark,
    required double screenWidth,
    required double dpr,
  }) {
    final resolvedPalette = _resolveNotePalette(note);
    final hasCustomColor =
        note.colorPalette != null && note.colorPalette!.trim().isNotEmpty;
    final paletteAccent =
        isDark ? resolvedPalette.darkAccent : resolvedPalette.lightAccent;
    final isAsset = note.contactImagePath?.startsWith('assets/') ?? true;
    final displayTime = note.hasPendingSnooze
        ? note.snoozeUntil!
        : note.isRepeating
            ? (note.nextAlarmTime ?? note.alarmTime)
            : note.alarmTime;
    final isPast =
        !note.isRepeating && (!note.isEnabled || note.nextAlarmTime == null);
    final avatarSize = compact ? 44.0 : (screenWidth < 380 ? 60.0 : 68.0);
    final avatarDecodeSize = (avatarSize * dpr).ceil();

    final BoxBorder cardBorder = note.isPinned
        ? Border.all(
            color: (hasCustomColor ? paletteAccent : Colors.pinkAccent)
                .withValues(alpha: 0.65),
            width: 2,
          )
        : hasCustomColor
            ? Border.all(
                color: paletteAccent.withValues(alpha: 0.45),
                width: 1.5,
              )
            : Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.07)
                    : Colors.black.withValues(alpha: 0.05),
              );

    final titleColor = isPast
        ? colorScheme.onSurface.withValues(alpha: 0.45)
        : (hasCustomColor
            ? (isDark ? resolvedPalette.darkText : resolvedPalette.lightText)
            : colorScheme.onSurface);

    final showSubtitleContact = note.contactName.trim().isNotEmpty &&
        note.contactName.trim().toLowerCase() !=
            note.title.trim().toLowerCase();

    final content = note.textContent;
    final preview = content == null || content.trim().isEmpty
        ? null
        : Padding(
            padding: EdgeInsets.only(top: compact ? 6 : 12),
            child: InteractiveNoteContent(
              content: content,
              isDarkSurface: isDark,
              isPast: isPast,
              colorPalette: resolvedPalette,
              collapsedMaxBlocks: compact ? 2 : 6,
              collapsedMaxLinesPerBlock: compact ? 2 : 5,
              showActionBar: !compact,
              showAddTask: !compact,
              fontSize: 14,
              onContentChanged: (updated) {
                context.read<NoteCubit?>()?.updateNoteTextContent(
                      note.id,
                      updated,
                    );
              },
            ),
          );

    return DeliberateSwipeToDelete(
      key: Key(note.id),
      background: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: 20),
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: Colors.red,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      confirmDismiss: () async {
        final keepInTrash = await TrashPreferences().enabled;
        if (!mounted || !context.mounted) return false;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(trOrFallback('note.deleteTitle', 'Notu Sil')),
            content: Text(
              (keepInTrash ? 'recovery.moveConfirm' : 'trash.delete_body').tr(),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(trOrFallback('picker.cancel', 'İptal')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(
                  trOrFallback('note.delete', 'Sil'),
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            ],
          ),
        );
        return confirmed == true;
      },
      onDismissed: () {
        if (!mounted || !context.mounted) return;
        unawaited(_deleteWithUndo(note));
      },
      child: GestureDetector(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => NoteEditorView(existingNote: note),
            ),
          );
        },
        child: RepaintBoundary(
          key: ValueKey('note-surface-${note.id}-$surfaceColor'),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(16),
                border: cardBorder,
                boxShadow: [
                  BoxShadow(
                    color: isDark
                        ? Colors.black.withValues(alpha: 0.34)
                        : Colors.black.withValues(alpha: 0.09),
                    offset: const Offset(3, 3),
                    blurRadius: 8,
                  ),
                  BoxShadow(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.04)
                        : Colors.white.withValues(alpha: 0.72),
                    offset: const Offset(-2, -2),
                    blurRadius: 6,
                  ),
                ],
              ),
              child: Padding(
                padding: EdgeInsets.all(compact ? 10 : 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Prominent full-width bold Title Header Row (more visible words, zero icon clutter)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 4,
                          height: 24,
                          margin: const EdgeInsets.only(top: 2, right: 10),
                          decoration: BoxDecoration(
                            color:
                                isPast ? Colors.grey.shade400 : paletteAccent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            note.title,
                            key: Key('note_title_${note.id}'),
                            maxLines: compact ? 2 : 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 18.5,
                              fontWeight: FontWeight.w800,
                              height: 1.24,
                              letterSpacing: -0.2,
                              color: titleColor,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Transform.scale(
                          scale: 0.88,
                          alignment: Alignment.topRight,
                          child: Switch(
                            key: ValueKey('note-delivery-${note.id}'),
                            value: note.deliveryMode == NoteDeliveryMode.call,
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                            onChanged: (value) async {
                              final cubit = context.read<NoteCubit>();
                              final saved = await cubit.setDeliveryMode(
                                note,
                                value
                                    ? NoteDeliveryMode.call
                                    : NoteDeliveryMode.notification,
                                context,
                              );
                              if (!saved &&
                                  context.mounted &&
                                  cubit.state is NoteMinuteConflict) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content:
                                          Text('note.alarmMinuteBusy'.tr())),
                                );
                              }
                            },
                            activeThumbColor: hasCustomColor
                                ? paletteAccent
                                : Colors.pinkAccent,
                          ),
                        ),
                      ],
                    ),
                    if (!note.isEnabled)
                      Text(
                        'note.disabled'.tr(),
                        style: textTheme.bodySmall,
                      ),
                    const SizedBox(height: 10),

                    // Avatar + Metadata + Media Badges + Pin Row
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: avatarSize,
                          height: avatarSize,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isPast
                                  ? Colors.grey.shade300
                                  : paletteAccent.withValues(alpha: 0.40),
                              width: 2,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: note.contactImagePath != null
                                ? (isAsset
                                    ? Image.asset(
                                        note.contactImagePath!,
                                        fit: BoxFit.cover,
                                        cacheWidth: avatarDecodeSize,
                                      )
                                    : Image.file(
                                        File(note.contactImagePath!),
                                        fit: BoxFit.cover,
                                        cacheWidth: avatarDecodeSize,
                                      ))
                                : Image.asset(
                                    'assets/images/manager.webp',
                                    fit: BoxFit.cover,
                                    cacheWidth: avatarDecodeSize,
                                  ),
                          ),
                        ),
                        SizedBox(width: compact ? 4 : 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showSubtitleContact) ...[
                                Text(
                                  note.contactName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: textTheme.bodyMedium?.color
                                        ?.withValues(alpha: 0.72),
                                  ),
                                ),
                                const SizedBox(height: 4),
                              ],
                              if (compact)
                                Text(
                                  _formatAlarmTime(context, displayTime),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: textTheme.bodySmall,
                                )
                              else
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.alarm,
                                          size: 14,
                                          color: isPast
                                              ? Colors.grey
                                              : (hasCustomColor
                                                  ? paletteAccent
                                                  : Colors.pinkAccent),
                                        ),
                                        const SizedBox(width: 4),
                                        Flexible(
                                          child: Text(
                                            _formatAlarmTime(
                                                context, displayTime),
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              color: isPast
                                                  ? Colors.grey
                                                  : (hasCustomColor
                                                      ? paletteAccent
                                                      : Colors.pinkAccent),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (note.isRepeating)
                                      NeumorphicIconButton(
                                        icon: Icons.repeat,
                                        size: 14,
                                        iconSize: 14,
                                        padding: const EdgeInsets.all(1),
                                        radius: 5,
                                        depth: 1,
                                        iconColor:
                                            isPast ? Colors.grey : Colors.teal,
                                        tooltip: trOrFallback(
                                          'note.repeat',
                                          'Tekrar',
                                        ),
                                      ),
                                    if (isPast)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.grey.shade200,
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          trOrFallback('note.past', 'Geçmiş'),
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: Colors.grey,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              if (!compact && _hasAnyMediaBadge(note)) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    if (note.textContent != null &&
                                        note.textContent!.trim().isNotEmpty)
                                      Icon(
                                        Icons.edit_note,
                                        size: 16,
                                        color: Colors.blue.shade400,
                                      ),
                                    if (!isActiveTab && note.hasVoice)
                                      Icon(
                                        Icons.mic,
                                        size: 16,
                                        color: Colors.orange.shade400,
                                      ),
                                    if (!isActiveTab && note.hasAudioFile)
                                      Icon(
                                        Icons.music_note,
                                        size: 16,
                                        color: Colors.pink.shade400,
                                      ),
                                    if (!isActiveTab && note.hasImages)
                                      Icon(
                                        Icons.image,
                                        size: 16,
                                        color: Colors.green.shade400,
                                      ),
                                    if (!isActiveTab && note.hasVideos)
                                      Icon(
                                        Icons.videocam,
                                        size: 16,
                                        color: Colors.purple.shade400,
                                      ),
                                    if (!isActiveTab && note.hasLinks)
                                      Icon(
                                        Icons.link,
                                        size: 16,
                                        color: Colors.indigo.shade400,
                                      ),
                                    if (note.ringtonePath != null)
                                      Icon(
                                        Icons.notifications_active,
                                        size: 16,
                                        color: Colors.red.shade400,
                                      ),
                                  ],
                                ),
                              ],
                              if (note.alarmSyncState != AlarmSyncState.ready ||
                                  note.hasPendingSnooze)
                                _buildAlarmStatus(context, note),
                            ],
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 36,
                            minHeight: 36,
                          ),
                          icon: Icon(
                            note.isPinned
                                ? Icons.push_pin
                                : Icons.push_pin_outlined,
                            size: 20,
                            color: note.isPinned
                                ? (hasCustomColor
                                    ? paletteAccent
                                    : Colors.pinkAccent)
                                : Colors.grey,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            context.read<NoteCubit>().togglePin(note.id);
                          },
                        ),
                      ],
                    ),

                    if (compact)
                      Expanded(
                        child: preview == null
                            ? const SizedBox.shrink()
                            : ClipRect(
                                child: OverflowBox(
                                  alignment: Alignment.topCenter,
                                  minHeight: 0,
                                  maxHeight: double.infinity,
                                  child: preview,
                                ),
                              ),
                      )
                    else if (preview != null)
                      preview,
                    if (compact)
                      Padding(
                        padding: EdgeInsets.only(top: compact ? 6 : 10),
                        child: Row(
                          children: [
                            Flexible(
                              child: InkWell(
                                key: Key('grid_note_show_more_${note.id}'),
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _showGridNoteDetailsSheet(
                                  context,
                                  note,
                                  resolvedPalette,
                                  isDark,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 2,
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.expand_more_rounded,
                                        size: 15,
                                        color: paletteAccent,
                                      ),
                                      const SizedBox(width: 2),
                                      Flexible(
                                        child: Text(
                                          trOrFallback(
                                            'noteInteractive.showMore',
                                            'Devamını gör',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: paletteAccent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              key: Key('grid_note_copy_${note.id}'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _copyGridNoteContent(context, note),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.copy_rounded,
                                      size: 13,
                                      color: colorScheme.onSurface
                                          .withValues(alpha: 0.72),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      trOrFallback(
                                        'noteInteractive.copy',
                                        'Kopyala',
                                      ),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: colorScheme.onSurface
                                            .withValues(alpha: 0.72),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (compact)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                          child: _buildNoteActionRow(
                            context,
                            note,
                            resolvedPalette,
                            compact: true,
                          ),
                        ),
                      )
                    else
                      _buildNoteActionRow(context, note, resolvedPalette),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _copyGridNoteContent(
    BuildContext context,
    NoteModel note,
  ) async {
    final textToCopy = (note.textContent?.trim().isNotEmpty ?? false)
        ? note.textContent!.trim()
        : note.title.trim();
    if (textToCopy.isEmpty) return;
    HapticFeedback.selectionClick();
    await Clipboard.setData(ClipboardData(text: textToCopy));
    if (!context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          trOrFallback('noteInteractive.copied', 'Not içeriği kopyalandı'),
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _showGridNoteDetailsSheet(
    BuildContext context,
    NoteModel note,
    NoteTextColorPalette resolvedPalette,
    bool isDark,
  ) async {
    HapticFeedback.selectionClick();
    final parentContext = context;
    final cubit = parentContext.read<NoteCubit?>();
    final hasContent = note.textContent?.trim().isNotEmpty ?? false;
    final subtitleParts = <String>[
      if (note.contactName.trim().isNotEmpty) note.contactName.trim(),
      _formatAlarmTime(parentContext, note.nextAlarmTime ?? note.alarmTime),
    ];
    await showModalBottomSheet<void>(
      context: parentContext,
      isScrollControlled: true,
      backgroundColor: Theme.of(parentContext).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        final theme = Theme.of(sheetCtx);
        final sheetPaletteAccent =
            isDark ? resolvedPalette.darkAccent : resolvedPalette.lightAccent;
        final maxSheetHeight = MediaQuery.sizeOf(sheetCtx).height * 0.82;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxSheetHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    note.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitleParts.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitleParts.join(' • '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color:
                            theme.colorScheme.onSurface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: hasContent
                          ? InteractiveNoteContent(
                              content: note.textContent!,
                              isDarkSurface: isDark,
                              colorPalette: resolvedPalette,
                              initiallyExpanded: true,
                              showActionBar: false,
                              showAddTask: false,
                              onContentChanged: cubit == null
                                  ? null
                                  : (updated) => cubit.updateNoteTextContent(
                                        note.id,
                                        updated,
                                      ),
                            )
                          : Text(
                              note.title.trim().isNotEmpty
                                  ? note.title.trim()
                                  : note.contactName.trim(),
                              style: theme.textTheme.bodyMedium,
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () => _copyGridNoteContent(sheetCtx, note),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: Text(
                          trOrFallback('noteInteractive.copy', 'Kopyala'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: sheetPaletteAccent,
                        ),
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          Navigator.push(
                            parentContext,
                            MaterialPageRoute(
                              builder: (_) =>
                                  NoteEditorView(existingNote: note),
                            ),
                          );
                        },
                        icon: const Icon(Icons.edit_rounded, size: 18),
                        label: Text(
                          trOrFallback('note.edit', 'Düzenle'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  bool _hasAnyMediaBadge(NoteModel note) {
    return (note.textContent?.trim().isNotEmpty ?? false) ||
        note.ringtonePath != null ||
        (!isActiveTab && (note.hasMultimedia || note.hasVoice));
  }

  Widget _buildNoteActionRow(
    BuildContext context,
    NoteModel note,
    NoteTextColorPalette resolvedPalette, {
    bool compact = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final buttonSize = compact ? 18.0 : 20.0;
    final buttonIconSize = compact ? 17.0 : 19.0;
    final buttonPadding =
        compact ? const EdgeInsets.all(6) : const EdgeInsets.all(8);
    final buttonRadius = compact ? 9.0 : 11.0;

    return Padding(
      padding: compact ? EdgeInsets.zero : const EdgeInsets.only(top: 10),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: compact ? 5 : 8,
          runSpacing: compact ? 5 : 8,
          children: [
            if (isActiveTab)
              NeumorphicIconButton(
                buttonKey: Key('calendar_note_btn_${note.id}'),
                isPremium: true,
                size: buttonSize,
                iconSize: buttonIconSize,
                padding: buttonPadding,
                radius: buttonRadius,
                icon: Icons.edit_calendar,
                iconColor: colorScheme.primary,
                tooltip: trOrFallback('call.addToCalendar', 'Takvime Ekle'),
                onPressed: () => _openCalendarInsert(context, note),
              ),
            NeumorphicIconButton(
              buttonKey: Key('share_note_btn_${note.id}'),
              isPremium: true,
              size: buttonSize,
              iconSize: buttonIconSize,
              padding: buttonPadding,
              radius: buttonRadius,
              icon: Icons.share_rounded,
              iconColor: Colors.teal,
              tooltip: trOrFallback('share.button', 'Paylaş'),
              onPressed: () => NoteShareService.promptAndShare(
                context,
                note,
                service: widget.shareService,
                premiumService: widget.premiumService,
              ),
            ),
            NeumorphicIconButton(
              buttonKey: Key('note_color_btn_${note.id}'),
              isPremium: true,
              size: buttonSize,
              iconSize: buttonIconSize,
              padding: buttonPadding,
              radius: buttonRadius,
              icon: Icons.palette_rounded,
              iconColor: resolvedPalette.swatch,
              tooltip: trOrFallback('noteInteractive.toolbarColor', 'Renk'),
              onPressed: () => _showPerNoteColorPicker(
                context,
                note,
                resolvedPalette,
              ),
            ),
            if (isActiveTab)
              for (final kind in NoteAttachmentKind.values)
                if (kind.items(note).isNotEmpty)
                  NeumorphicIconButton(
                    buttonKey: Key('${kind.name}_note_btn_${note.id}'),
                    size: buttonSize,
                    iconSize: buttonIconSize,
                    padding: buttonPadding,
                    radius: buttonRadius,
                    icon: kind.icon,
                    iconColor: colorScheme.primary,
                    tooltip: kind.label.tr(),
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => NoteAttachmentPreview(
                        kind: kind,
                        items: kind.items(note),
                      ),
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  Future<void> _showPerNoteColorPicker(
    BuildContext context,
    NoteModel note,
    NoteTextColorPalette activePalette,
  ) async {
    if (!await ensurePremiumAccess(Navigator.of(context),
            service: widget.premiumService) ||
        !context.mounted) {
      return;
    }
    HapticFeedback.selectionClick();
    final isUsingDefault =
        note.colorPalette == null || note.colorPalette!.trim().isEmpty;
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    NeumorphicIconButton(
                      icon: Icons.palette_rounded,
                      iconColor: activePalette.swatch,
                      size: 20,
                      iconSize: 16,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trOrFallback(
                              'noteColor.perNoteTitle',
                              'Bu Notun Rengi',
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            note.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade600,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    NeumorphicIconButton(
                      buttonKey: Key('note_color_default_${note.id}'),
                      icon: Icons.auto_awesome_rounded,
                      iconColor: _defaultPalette.swatch,
                      tooltip: trOrFallback(
                        'noteColor.useDefault',
                        'Varsayılan',
                      ),
                      size: 20,
                      iconSize: 16,
                      depth: isUsingDefault ? -2 : 2,
                      onPressed: () async {
                        HapticFeedback.selectionClick();
                        try {
                          await context
                              .read<NoteCubit>()
                              .updateNoteColorPalette(note.id, null);
                        } catch (_) {}
                        if (sheetCtx.mounted) {
                          Navigator.pop(sheetCtx);
                        }
                      },
                    ),
                    for (final palette in NoteTextColorPalette.values)
                      NeumorphicColorSwatch(
                        buttonKey: Key(
                          'note_color_${note.id}_${palette.storageValue}',
                        ),
                        color: palette.swatch,
                        selected: !isUsingDefault && activePalette == palette,
                        tooltip: trOrFallback(
                          palette.labelKey,
                          palette.fallbackLabel,
                        ),
                        onTap: () async {
                          HapticFeedback.selectionClick();
                          try {
                            await context
                                .read<NoteCubit>()
                                .updateNoteColorPalette(
                                  note.id,
                                  palette.storageValue,
                                );
                          } catch (_) {}
                          if (sheetCtx.mounted) {
                            Navigator.pop(sheetCtx);
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _openCalendarInsert(BuildContext context, NoteModel note) async {
    if (!await ensurePremiumAccess(Navigator.of(context),
            service: widget.premiumService) ||
        !context.mounted) {
      return;
    }
    HapticFeedback.selectionClick();
    final messenger = ScaffoldMessenger.of(context);
    const service = ManualCalendarInsertService();
    final result = await service.openForNote(note);
    if (!context.mounted) return;
    if (!result.opened) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(result.message ?? 'Takvim uygulaması açılamadı.'),
          backgroundColor: Colors.red.shade700,
        ),
      );
      return;
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          result.saved
              ? 'Takvime kaydedildi.'
              : 'Takvim ekranı açıldı. Kaydet’i seçerek tamamlayın.',
        ),
      ),
    );
  }

  Widget _buildAlarmStatus(BuildContext context, NoteModel note) {
    final isFailure = note.alarmSyncError != null ||
        note.alarmSyncState == AlarmSyncState.error;
    final statusColor = isFailure ? Colors.redAccent : Colors.orange;
    String? syncText;
    switch (note.alarmSyncState) {
      case AlarmSyncState.pending:
        syncText = 'Alarm eşitleniyor…';
      case AlarmSyncState.error:
        syncText = trOrFallback('note.syncError', 'Alarm kurulamadı');
      case AlarmSyncState.pendingDelete:
        syncText = isFailure
            ? trOrFallback('note.syncPendingDelete', 'Silme tamamlanamadı')
            : 'Siliniyor…';
      case AlarmSyncState.ready:
        syncText = null;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [
          if (syncText != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                syncText,
                style: TextStyle(
                  color: statusColor,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (isFailure || note.alarmSyncState == AlarmSyncState.pendingDelete)
            InkWell(
              onTap: () => context.read<NoteCubit>().retryAlarmSync(note.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                child: Text(
                  trOrFallback('note.retry', 'Yeniden dene'),
                  style: const TextStyle(
                    color: Colors.pinkAccent,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          if (note.hasPendingSnooze)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: Colors.blueAccent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${trOrFallback('note.snoozedUntil', 'Ertelendi:')} ${_getSnoozeTimeFormat().format(note.snoozeUntil!)}',
                style: const TextStyle(
                  color: Colors.blueAccent,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  DateFormat _getSnoozeTimeFormat() =>
      _snoozeTimeFormat ??= DateFormat('HH:mm');

  String _formatAlarmTime(BuildContext context, DateTime time) {
    final locale = EasyLocalization.of(context)?.locale.toString();
    if (_alarmDateFormat == null || _cachedLocale != locale) {
      _cachedLocale = locale;
      try {
        _alarmDateFormat = DateFormat('d MMM, HH:mm', locale);
      } catch (_) {
        _alarmDateFormat = DateFormat('d MMM, HH:mm');
      }
    }
    return _alarmDateFormat!.format(time);
  }
}
