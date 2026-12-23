import 'package:flutter/material.dart';

/// Categories for grouping tutorial lessons in the hub filter bar.
enum TutorialCategory {
  basics(
    key: 'basics',
    icon: Icons.edit_note_rounded,
    accentColor: Color(0xFF00897B),
  ),
  quickNote(
    key: 'quick_note',
    icon: Icons.bolt_rounded,
    accentColor: Color(0xFFEF6C00),
  ),
  textSelection(
    key: 'text_selection',
    icon: Icons.text_fields_rounded,
    accentColor: Color(0xFF3949AB),
  ),
  shareLink(
    key: 'share_link',
    icon: Icons.link_rounded,
    accentColor: Color(0xFF1E88E5),
  ),
  shareImage(
    key: 'share_image',
    icon: Icons.photo_library_rounded,
    accentColor: Color(0xFFD81B60),
  ),
  widgets(
    key: 'widgets',
    icon: Icons.widgets_rounded,
    accentColor: Color(0xFF5E35B1),
  );

  const TutorialCategory({
    required this.key,
    required this.icon,
    required this.accentColor,
  });

  final String key;
  final IconData icon;
  final Color accentColor;

  String get labelKey => 'tutorial.cat.$key';
}

/// Visual mockup kind rendered inside each tutorial step card.
enum TutorialVisualKind {
  firstNote,
  editorDelete,
  naturalTime,
  quickSettings,
  selectDemo,
  shareLinkFlow,
  tappableLink,
  shareImageSingle,
  shareImageMulti,
  widgetAdd,
  widgetAnalogy,
  widgetMainDemo,
  widgetQuickMini,
}

/// Single interactive or illustrated step inside a [TutorialLessonSpec].
class TutorialStepSpec {
  const TutorialStepSpec({
    required this.titleKey,
    required this.bodyKey,
    required this.visualKind,
  });

  final String titleKey;
  final String bodyKey;
  final TutorialVisualKind visualKind;
}

/// Full specification for a tutorial lesson card & step-by-step walkthrough.
class TutorialLessonSpec {
  const TutorialLessonSpec({
    required this.id,
    required this.category,
    required this.icon,
    required this.accentColor,
    required this.minutes,
    required this.steps,
    this.showsPremiumNote = false,
    this.canTryOpenEditor = false,
  });

  final String id;
  final TutorialCategory category;
  final IconData icon;
  final Color accentColor;
  final int minutes;
  final List<TutorialStepSpec> steps;
  final bool showsPremiumNote;
  final bool canTryOpenEditor;

  String get titleKey => 'tutorial.lessons.$id.title';
  String get summaryKey => 'tutorial.lessons.$id.summary';
  String get tipKey => 'tutorial.lessons.$id.tip';
}

List<TutorialStepSpec> _stepsFor(
  String id,
  List<TutorialVisualKind> visuals,
) {
  return List<TutorialStepSpec>.generate(
    visuals.length,
    (index) {
      final n = index + 1;
      return TutorialStepSpec(
        titleKey: 'tutorial.lessons.$id.s${n}Title',
        bodyKey: 'tutorial.lessons.$id.s${n}Body',
        visualKind: visuals[index],
      );
    },
    growable: false,
  );
}

/// Ordered catalog of all 13 interactive tutorial lessons.
final List<TutorialLessonSpec> kTutorialLessons =
    List<TutorialLessonSpec>.unmodifiable([
  TutorialLessonSpec(
    id: 'basics_first_note',
    category: TutorialCategory.basics,
    icon: Icons.add_alert_rounded,
    accentColor: const Color(0xFF00897B),
    minutes: 2,
    canTryOpenEditor: true,
    steps: _stepsFor('basics_first_note', const [
      TutorialVisualKind.firstNote,
      TutorialVisualKind.firstNote,
      TutorialVisualKind.firstNote,
    ]),
  ),
  TutorialLessonSpec(
    id: 'basics_edit_delete',
    category: TutorialCategory.basics,
    icon: Icons.delete_sweep_rounded,
    accentColor: const Color(0xFFE53935),
    minutes: 2,
    canTryOpenEditor: true,
    steps: _stepsFor('basics_edit_delete', const [
      TutorialVisualKind.editorDelete,
      TutorialVisualKind.editorDelete,
      TutorialVisualKind.editorDelete,
    ]),
  ),
  TutorialLessonSpec(
    id: 'quick_natural_time',
    category: TutorialCategory.quickNote,
    icon: Icons.auto_awesome_rounded,
    accentColor: const Color(0xFFEF6C00),
    minutes: 2,
    steps: _stepsFor('quick_natural_time', const [
      TutorialVisualKind.naturalTime,
      TutorialVisualKind.naturalTime,
      TutorialVisualKind.naturalTime,
    ]),
  ),
  TutorialLessonSpec(
    id: 'quick_note_settings',
    category: TutorialCategory.quickNote,
    icon: Icons.tune_rounded,
    accentColor: const Color(0xFFF57C00),
    minutes: 2,
    steps: _stepsFor('quick_note_settings', const [
      TutorialVisualKind.quickSettings,
      TutorialVisualKind.quickSettings,
      TutorialVisualKind.quickSettings,
    ]),
  ),
  TutorialLessonSpec(
    id: 'select_words_sentences',
    category: TutorialCategory.textSelection,
    icon: Icons.highlight_alt_rounded,
    accentColor: const Color(0xFF3949AB),
    minutes: 2,
    canTryOpenEditor: true,
    steps: _stepsFor('select_words_sentences', const [
      TutorialVisualKind.selectDemo,
      TutorialVisualKind.selectDemo,
      TutorialVisualKind.selectDemo,
      TutorialVisualKind.selectDemo,
    ]),
  ),
  TutorialLessonSpec(
    id: 'share_links_guide',
    category: TutorialCategory.shareLink,
    icon: Icons.share_rounded,
    accentColor: const Color(0xFF1E88E5),
    minutes: 2,
    steps: _stepsFor('share_links_guide', const [
      TutorialVisualKind.shareLinkFlow,
      TutorialVisualKind.shareLinkFlow,
      TutorialVisualKind.shareLinkFlow,
    ]),
  ),
  TutorialLessonSpec(
    id: 'share_links_inside_note',
    category: TutorialCategory.shareLink,
    icon: Icons.open_in_new_rounded,
    accentColor: const Color(0xFF039BE5),
    minutes: 1,
    steps: _stepsFor('share_links_inside_note', const [
      TutorialVisualKind.tappableLink,
      TutorialVisualKind.tappableLink,
    ]),
  ),
  TutorialLessonSpec(
    id: 'share_single_image',
    category: TutorialCategory.shareImage,
    icon: Icons.image_rounded,
    accentColor: const Color(0xFFD81B60),
    minutes: 2,
    steps: _stepsFor('share_single_image', const [
      TutorialVisualKind.shareImageSingle,
      TutorialVisualKind.shareImageSingle,
      TutorialVisualKind.shareImageSingle,
    ]),
  ),
  TutorialLessonSpec(
    id: 'share_multi_images',
    category: TutorialCategory.shareImage,
    icon: Icons.collections_rounded,
    accentColor: const Color(0xFFC2185B),
    minutes: 2,
    showsPremiumNote: true,
    steps: _stepsFor('share_multi_images', const [
      TutorialVisualKind.shareImageMulti,
      TutorialVisualKind.shareImageMulti,
      TutorialVisualKind.shareImageMulti,
    ]),
  ),
  TutorialLessonSpec(
    id: 'widget_how_to_add',
    category: TutorialCategory.widgets,
    icon: Icons.add_to_home_screen_rounded,
    accentColor: const Color(0xFF5E35B1),
    minutes: 3,
    steps: _stepsFor('widget_how_to_add', const [
      TutorialVisualKind.widgetAdd,
      TutorialVisualKind.widgetAdd,
      TutorialVisualKind.widgetAdd,
      TutorialVisualKind.widgetAdd,
    ]),
  ),
  TutorialLessonSpec(
    id: 'widget_what_is',
    category: TutorialCategory.widgets,
    icon: Icons.sticky_note_2_rounded,
    accentColor: const Color(0xFF7E57C2),
    minutes: 1,
    steps: _stepsFor('widget_what_is', const [
      TutorialVisualKind.widgetAnalogy,
      TutorialVisualKind.widgetAnalogy,
    ]),
  ),
  TutorialLessonSpec(
    id: 'widget_main_notes',
    category: TutorialCategory.widgets,
    icon: Icons.dashboard_customize_rounded,
    accentColor: const Color(0xFF512DA8),
    minutes: 2,
    steps: _stepsFor('widget_main_notes', const [
      TutorialVisualKind.widgetMainDemo,
      TutorialVisualKind.widgetMainDemo,
      TutorialVisualKind.widgetMainDemo,
    ]),
  ),
  TutorialLessonSpec(
    id: 'widget_quick_note',
    category: TutorialCategory.widgets,
    icon: Icons.add_box_rounded,
    accentColor: const Color(0xFF673AB7),
    minutes: 1,
    showsPremiumNote: true,
    steps: _stepsFor('widget_quick_note', const [
      TutorialVisualKind.widgetQuickMini,
      TutorialVisualKind.widgetQuickMini,
    ]),
  ),
]);
