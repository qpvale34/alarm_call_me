import 'package:clock_analog/services/tutorial_preferences.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_catalog.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_visuals.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Step-by-step interactive lesson screen for a single [TutorialLessonSpec].
class TutorialLessonPage extends StatefulWidget {
  const TutorialLessonPage({
    super.key,
    required this.lesson,
    required this.allLessons,
    required this.preferences,
    this.initialCompleted = false,
    this.onShowActiveTab,
  });

  final TutorialLessonSpec lesson;
  final List<TutorialLessonSpec> allLessons;
  final TutorialPreferences preferences;
  final bool initialCompleted;
  final VoidCallback? onShowActiveTab;

  @override
  State<TutorialLessonPage> createState() => _TutorialLessonPageState();
}

class _TutorialLessonPageState extends State<TutorialLessonPage> {
  late final PageController _pageController;
  int _currentStep = 0;
  late bool _isCompleted = widget.initialCompleted;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  TutorialLessonSpec? get _nextLesson {
    final idx = widget.allLessons.indexWhere((l) => l.id == widget.lesson.id);
    if (idx < 0 || idx + 1 >= widget.allLessons.length) return null;
    return widget.allLessons[idx + 1];
  }

  Future<void> _goToStep(int step) async {
    if (step < 0 || step >= widget.lesson.steps.length) return;
    await _pageController.animateToPage(
      step,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _finishLesson() async {
    await widget.preferences.markCompleted(widget.lesson.id);
    if (!mounted) return;
    setState(() => _isCompleted = true);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('tutorial.doneSnack'.tr()),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  void _openNextLesson() {
    final next = _nextLesson;
    if (next == null) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => TutorialLessonPage(
          lesson: next,
          allLessons: widget.allLessons,
          preferences: widget.preferences,
          onShowActiveTab: widget.onShowActiveTab,
        ),
      ),
    );
  }

  void _tryOpenEditor() {
    NoteCubit? cubit;
    try {
      cubit = context.read<NoteCubit>();
    } catch (_) {
      cubit = null;
    }

    if (cubit == null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('tutorial.tryItHint'.tr()),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return;
    }

    NoteEditorView.open(
      Navigator.of(context),
      onDeleted: widget.onShowActiveTab,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    final steps = widget.lesson.steps;
    final accent = widget.lesson.accentColor;
    final isLastStep = _currentStep == steps.length - 1;

    return Scaffold(
      key: Key('tutorial_lesson_page_${widget.lesson.id}'),
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          key: const Key('tutorial_lesson_back_btn'),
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
                  color: accent.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
              child: SizedBox(
                width: 34,
                height: 34,
                child: Icon(widget.lesson.icon, size: 18, color: accent),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.lesson.titleKey.tr(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Center(
              child: Container(
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 9,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: (_isCompleted ? Colors.teal : accent)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _isCompleted
                      ? 'tutorial.completedBadge'.tr()
                      : 'tutorial.minutesShort'.tr(
                          namedArgs: {'min': '${widget.lesson.minutes}'},
                        ),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: _isCompleted ? Colors.teal.shade800 : accent,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (_currentStep + 1) / steps.length,
                        minHeight: 7,
                        backgroundColor: accent.withValues(alpha: 0.14),
                        valueColor: AlwaysStoppedAnimation<Color>(accent),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${_currentStep + 1} / ${steps.length}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.grey.shade700,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: steps.length,
                onPageChanged: (index) => setState(() => _currentStep = index),
                itemBuilder: (context, index) {
                  final step = steps[index];
                  final isStepLast = index == steps.length - 1;
                  return SingleChildScrollView(
                    padding: const EdgeInsetsDirectional.fromSTEB(
                      20,
                      8,
                      20,
                      16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TutorialVisualMockup(
                          kind: step.visualKind,
                          stepIndex: index,
                          accentColor: accent,
                        ),
                        const SizedBox(height: 16),
                        Neumorphic(
                          style: NeumorphicStyle(
                            depth: 4,
                            intensity: 0.65,
                            color: bg,
                            boxShape: NeumorphicBoxShape.roundRect(
                              BorderRadius.circular(18),
                            ),
                          ),
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                step.titleKey.tr(),
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                step.bodyKey.tr(),
                                style: TextStyle(
                                  fontSize: 14.5,
                                  height: 1.45,
                                  color: Colors.grey.shade800,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isStepLast) ...[
                          const SizedBox(height: 14),
                          _InfoCallout(
                            icon: Icons.lightbulb_rounded,
                            color: Colors.amber.shade800,
                            title: 'tutorial.tipLabel'.tr(),
                            body: widget.lesson.tipKey.tr(),
                          ),
                          if (widget.lesson.showsPremiumNote) ...[
                            const SizedBox(height: 10),
                            _InfoCallout(
                              icon: Icons.workspace_premium_outlined,
                              color: Colors.deepOrange,
                              body: 'tutorial.premiumNote'.tr(),
                            ),
                          ],
                          if (widget.lesson.canTryOpenEditor) ...[
                            const SizedBox(height: 12),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: OutlinedButton.icon(
                                key: const Key('tutorial_try_open_editor_btn'),
                                onPressed: _tryOpenEditor,
                                icon: const Icon(Icons.open_in_new_rounded),
                                label: Text('tutorial.tryOpenEditor'.tr()),
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  steps.length,
                  (i) => AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: i == _currentStep ? 20 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: i == _currentStep
                          ? accent
                          : accent.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 16),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  if (_currentStep > 0)
                    OutlinedButton.icon(
                      key: const Key('tutorial_prev_step_btn'),
                      onPressed: () => _goToStep(_currentStep - 1),
                      icon: const Icon(Icons.arrow_back_rounded, size: 18),
                      label: Text('tutorial.prevStep'.tr()),
                    ),
                  if (!isLastStep)
                    FilledButton.icon(
                      key: const Key('tutorial_next_step_btn'),
                      style: FilledButton.styleFrom(backgroundColor: accent),
                      onPressed: () => _goToStep(_currentStep + 1),
                      icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                      label: Text('tutorial.nextStep'.tr()),
                    )
                  else if (!_isCompleted)
                    FilledButton.icon(
                      key: const Key('tutorial_finish_lesson_btn'),
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.teal.shade700,
                      ),
                      onPressed: _finishLesson,
                      icon: const Icon(Icons.star_rounded, size: 18),
                      label: Text('tutorial.finishLesson'.tr()),
                    )
                  else ...[
                    OutlinedButton(
                      key: const Key('tutorial_back_to_hub_btn'),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text('tutorial.backToHub'.tr()),
                    ),
                    if (_nextLesson != null)
                      FilledButton.icon(
                        key: const Key('tutorial_next_lesson_btn'),
                        style: FilledButton.styleFrom(backgroundColor: accent),
                        onPressed: _openNextLesson,
                        icon: const Icon(Icons.skip_next_rounded, size: 18),
                        label: Text('tutorial.nextLesson'.tr()),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCallout extends StatelessWidget {
  const _InfoCallout({
    required this.icon,
    required this.color,
    this.title,
    required this.body,
  });

  final IconData icon;
  final Color color;
  final String? title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null) ...[
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  body,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: Colors.grey.shade800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
