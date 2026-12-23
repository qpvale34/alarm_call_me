import 'dart:async';

import 'package:clock_analog/services/tutorial_preferences.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_catalog.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_lesson_page.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Clean Neumorphic tutorial hub displaying progress, category filters, and all lessons.
class TutorialView extends StatefulWidget {
  const TutorialView({
    super.key,
    this.preferences,
    this.onShowActiveTab,
  });

  final TutorialPreferences? preferences;
  final VoidCallback? onShowActiveTab;

  @override
  State<TutorialView> createState() => _TutorialViewState();
}

class _TutorialViewState extends State<TutorialView> {
  late final TutorialPreferences _preferences =
      widget.preferences ?? TutorialPreferences();

  Set<String> _completedIds = <String>{};
  TutorialCategory? _selectedCategory;

  @override
  void initState() {
    super.initState();
    unawaited(_loadProgress());
  }

  Future<void> _loadProgress() async {
    final completed = await _preferences.loadCompletedLessons();
    if (!mounted) return;
    setState(() => _completedIds = completed);
  }

  List<TutorialLessonSpec> get _filteredLessons {
    final category = _selectedCategory;
    if (category == null) return kTutorialLessons;
    return kTutorialLessons
        .where((lesson) => lesson.category == category)
        .toList(growable: false);
  }

  Future<void> _openLesson(TutorialLessonSpec lesson) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TutorialLessonPage(
          lesson: lesson,
          allLessons: kTutorialLessons,
          preferences: _preferences,
          initialCompleted: _completedIds.contains(lesson.id),
          onShowActiveTab: widget.onShowActiveTab,
        ),
      ),
    );
    if (mounted) {
      await _loadProgress();
    }
  }

  Future<void> _confirmReset() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('tutorial.resetTitle'.tr()),
        content: Text('tutorial.resetConfirm'.tr()),
        actions: [
          TextButton(
            key: const Key('tutorial_reset_cancel_btn'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text('tutorial.cancel'.tr()),
          ),
          FilledButton(
            key: const Key('tutorial_reset_confirm_btn'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text('tutorial.resetButton'.tr()),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _preferences.resetProgress();
    if (mounted) {
      await _loadProgress();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final lessons = _filteredLessons;
    final doneCount = _completedIds.length;
    final totalCount = kTutorialLessons.length;
    final progress = totalCount == 0 ? 0.0 : doneCount / totalCount;

    return Scaffold(
      key: const Key('tutorial_hub_view'),
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          key: const Key('tutorial_hub_back_btn'),
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 20,
            color: Theme.of(context).iconTheme.color ?? Colors.black87,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Row(
          children: [
            Neumorphic(
              style: NeumorphicStyle(
                depth: 3,
                intensity: 0.7,
                shape: NeumorphicShape.convex,
                color: bg,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(11),
                ),
                border: NeumorphicBorder(
                  color: Colors.teal.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
              child: const SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  Icons.school_rounded,
                  size: 19,
                  color: Colors.teal,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'tutorial.hubTitle'.tr(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            key: const Key('tutorial_reset_btn'),
            onPressed: _confirmReset,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text('tutorial.resetButton'.tr()),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 24),
          children: [
            Row(
              children: [
                const Icon(
                  Icons.rocket_launch_rounded,
                  color: Colors.deepOrange,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'tutorial.hubSubtitle'.tr(),
                    style: TextStyle(
                      fontSize: 13.5,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Neumorphic(
              key: const Key('tutorial_progress_card'),
              style: NeumorphicStyle(
                depth: 4,
                intensity: 0.65,
                color: bg,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(18),
                ),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        color: Colors.amber,
                        size: 24,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'tutorial.progressLabel'.tr(
                            namedArgs: {
                              'done': '$doneCount',
                              'total': '$totalCount',
                            },
                          ),
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 8,
                      backgroundColor: Colors.teal.withValues(alpha: 0.14),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Colors.teal,
                      ),
                    ),
                  ),
                  if (doneCount == totalCount && totalCount > 0) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.teal.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'tutorial.allDoneBanner'.tr(),
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.teal.shade800,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      key: const Key('tutorial_cat_all'),
                      label: Text('tutorial.cat.all'.tr()),
                      selected: _selectedCategory == null,
                      onSelected: (_) =>
                          setState(() => _selectedCategory = null),
                    ),
                  ),
                  for (final category in TutorialCategory.values)
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: ChoiceChip(
                        key: Key('tutorial_cat_${category.key}'),
                        avatar: Icon(
                          category.icon,
                          size: 16,
                          color: category.accentColor,
                        ),
                        label: Text(category.labelKey.tr()),
                        selected: _selectedCategory == category,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = category),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            for (final lesson in lessons)
              _TutorialLessonCard(
                lesson: lesson,
                isCompleted: _completedIds.contains(lesson.id),
                onTap: () => _openLesson(lesson),
              ),
          ],
        ),
      ),
    );
  }
}

class _TutorialLessonCard extends StatelessWidget {
  const _TutorialLessonCard({
    required this.lesson,
    required this.isCompleted,
    required this.onTap,
  });

  final TutorialLessonSpec lesson;
  final bool isCompleted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final accent = lesson.accentColor;

    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 14),
      child: GestureDetector(
        key: Key('tutorial_lesson_${lesson.id}'),
        onTap: onTap,
        child: Neumorphic(
          style: NeumorphicStyle(
            depth: 4,
            intensity: 0.65,
            color: bg,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(18)),
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Neumorphic(
                style: NeumorphicStyle(
                  depth: 3,
                  intensity: 0.72,
                  shape: NeumorphicShape.convex,
                  color: bg,
                  boxShape: NeumorphicBoxShape.roundRect(
                    BorderRadius.circular(14),
                  ),
                  border: NeumorphicBorder(
                    color: accent.withValues(alpha: 0.25),
                    width: 1,
                  ),
                ),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(lesson.icon, color: accent, size: 24),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lesson.titleKey.tr(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lesson.summaryKey.tr(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _TagPill(
                          label: 'tutorial.minutesShort'.tr(
                            namedArgs: {'min': '${lesson.minutes}'},
                          ),
                          color: accent,
                        ),
                        _TagPill(
                          label: 'tutorial.easyBadge'.tr(),
                          color: Colors.indigo,
                        ),
                        if (isCompleted)
                          _TagPill(
                            label: 'tutorial.completedBadge'.tr(),
                            color: Colors.teal.shade700,
                            icon: Icons.check_circle_rounded,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 16,
                color: Colors.grey.shade500,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({
    required this.label,
    required this.color,
    this.icon,
  });

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 8,
        vertical: 3,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
