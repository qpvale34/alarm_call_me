import 'package:clock_analog/view/tutorial_view/tutorial_catalog.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Pure-Flutter interactive and illustrated mockup cards for tutorial steps.
class TutorialVisualMockup extends StatelessWidget {
  const TutorialVisualMockup({
    super.key,
    required this.kind,
    required this.stepIndex,
    required this.accentColor,
  });

  final TutorialVisualKind kind;
  final int stepIndex;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Neumorphic(
      style: NeumorphicStyle(
        depth: 4,
        intensity: 0.65,
        color: bg,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(18)),
      ),
      padding: const EdgeInsetsDirectional.all(14),
      child: switch (kind) {
        TutorialVisualKind.firstNote => _FirstNoteMockup(
            stepIndex: stepIndex,
            accentColor: accentColor,
          ),
        TutorialVisualKind.editorDelete => _EditorDeleteMockup(
            stepIndex: stepIndex,
            accentColor: accentColor,
          ),
        TutorialVisualKind.naturalTime => _NaturalTimeMockup(
            stepIndex: stepIndex,
            accentColor: accentColor,
          ),
        TutorialVisualKind.quickSettings => _QuickSettingsMockup(
            stepIndex: stepIndex,
            accentColor: accentColor,
          ),
        TutorialVisualKind.selectDemo => _InteractiveSelectDemo(
            accentColor: accentColor,
          ),
        TutorialVisualKind.shareLinkFlow => _ShareLinkFlowMockup(
            stepIndex: stepIndex,
            accentColor: accentColor,
          ),
        TutorialVisualKind.tappableLink => _TappableLinkMockup(
            accentColor: accentColor,
          ),
        TutorialVisualKind.shareImageSingle => _ShareImageSingleMockup(
            accentColor: accentColor,
          ),
        TutorialVisualKind.shareImageMulti => _ShareImageMultiMockup(
            accentColor: accentColor,
          ),
        TutorialVisualKind.widgetAdd => _WidgetAddMockup(
            stepIndex: stepIndex,
            accentColor: accentColor,
          ),
        TutorialVisualKind.widgetAnalogy => _WidgetAnalogyMockup(
            accentColor: accentColor,
          ),
        TutorialVisualKind.widgetMainDemo => _InteractiveWidgetMainDemo(
            accentColor: accentColor,
          ),
        TutorialVisualKind.widgetQuickMini => _WidgetQuickMiniMockup(
            accentColor: accentColor,
          ),
      },
    );
  }
}

class _PhoneFrame extends StatelessWidget {
  const _PhoneFrame({
    required this.accentColor,
    required this.child,
  });

  final Color accentColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bg = Theme.of(context).scaffoldBackgroundColor;
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.all(12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.28),
          width: 1.5,
        ),
      ),
      child: child,
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    required this.icon,
    required this.label,
    required this.color,
    this.filled = false,
  });

  final IconData icon;
  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: 10,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 16,
            color: filled ? Colors.white : color,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: filled ? Colors.white : color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FirstNoteMockup extends StatefulWidget {
  const _FirstNoteMockup({
    required this.stepIndex,
    required this.accentColor,
  });

  final int stepIndex;
  final Color accentColor;

  @override
  State<_FirstNoteMockup> createState() => _FirstNoteMockupState();
}

class _FirstNoteMockupState extends State<_FirstNoteMockup> {
  bool _isCallMode = true;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: widget.accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: widget.accentColor.withValues(alpha: 0.15),
                child: Icon(
                  Icons.edit_note_rounded,
                  size: 18,
                  color: widget.accentColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'tutorial.demo.quickSampleInput'.tr(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              GestureDetector(
                onTap: () => setState(() => _isCallMode = true),
                child: _PillBadge(
                  icon: Icons.call_rounded,
                  label: '09:00',
                  color: widget.accentColor,
                  filled: _isCallMode,
                ),
              ),
              GestureDetector(
                onTap: () => setState(() => _isCallMode = false),
                child: _PillBadge(
                  icon: Icons.notifications_active_rounded,
                  label: '21:00',
                  color: Colors.deepPurple,
                  filled: !_isCallMode,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 14,
                vertical: 7,
              ),
              decoration: BoxDecoration(
                color: widget.accentColor,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditorDeleteMockup extends StatefulWidget {
  const _EditorDeleteMockup({
    required this.stepIndex,
    required this.accentColor,
  });

  final int stepIndex;
  final Color accentColor;

  @override
  State<_EditorDeleteMockup> createState() => _EditorDeleteMockupState();
}

class _EditorDeleteMockupState extends State<_EditorDeleteMockup> {
  bool _deleted = false;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: widget.accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsetsDirectional.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              'tutorial.demo.editorBody'.tr(),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                decoration: _deleted ? TextDecoration.lineThrough : null,
                color: _deleted ? Colors.grey : Colors.black87,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _deleted = !_deleted),
                  child: Container(
                    padding: const EdgeInsetsDirectional.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _deleted
                          ? Colors.teal.withValues(alpha: 0.14)
                          : Colors.red.shade600,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _deleted
                              ? Icons.restore_from_trash_rounded
                              : Icons.delete_outline_rounded,
                          size: 16,
                          color: _deleted ? Colors.teal.shade800 : Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            _deleted
                                ? 'tutorial.demo.trashSaved'.tr()
                                : 'tutorial.demo.editorDeleteBtn'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _deleted
                                  ? Colors.teal.shade800
                                  : Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NaturalTimeMockup extends StatelessWidget {
  const _NaturalTimeMockup({
    required this.stepIndex,
    required this.accentColor,
  });

  final int stepIndex;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsetsDirectional.all(10),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.8),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accentColor.withValues(alpha: 0.3)),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, color: accentColor, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'tutorial.demo.quickSampleInput'.tr(),
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: accentColor, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: _PillBadge(
                  icon: Icons.schedule_rounded,
                  label: 'tutorial.demo.quickSampleTime'.tr(),
                  color: accentColor,
                  filled: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickSettingsMockup extends StatefulWidget {
  const _QuickSettingsMockup({
    required this.stepIndex,
    required this.accentColor,
  });

  final int stepIndex;
  final Color accentColor;

  @override
  State<_QuickSettingsMockup> createState() => _QuickSettingsMockupState();
}

class _QuickSettingsMockupState extends State<_QuickSettingsMockup> {
  bool _callDefault = true;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: widget.accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PillBadge(
                icon: Icons.wb_sunny_rounded,
                label: '09:00',
                color: Colors.amber.shade800,
              ),
              _PillBadge(
                icon: Icons.nightlight_round,
                label: '21:00',
                color: Colors.indigo,
              ),
              _PillBadge(
                icon: Icons.repeat_rounded,
                label: '1x / 7d',
                color: Colors.teal,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                _callDefault
                    ? Icons.call_rounded
                    : Icons.notifications_active_rounded,
                color: widget.accentColor,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'tutorial.demo.quickSampleTime'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Switch.adaptive(
                value: _callDefault,
                onChanged: (v) => setState(() => _callDefault = v),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InteractiveSelectDemo extends StatefulWidget {
  const _InteractiveSelectDemo({required this.accentColor});

  final Color accentColor;

  @override
  State<_InteractiveSelectDemo> createState() => _InteractiveSelectDemoState();
}

class _InteractiveSelectDemoState extends State<_InteractiveSelectDemo> {
  int? _selectedSample;
  String? _lastAction;
  bool _showQuickPreview = false;

  void _selectSample(int index) {
    setState(() {
      _selectedSample = index;
      _lastAction = null;
      _showQuickPreview = false;
    });
  }

  void _triggerAction(String actionKey, {bool openPreview = false}) {
    setState(() {
      _lastAction = actionKey;
      _showQuickPreview = openPreview;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selectedText = _selectedSample == 1
        ? 'tutorial.demo.selectSample1'.tr()
        : _selectedSample == 2
            ? 'tutorial.demo.selectSample2'.tr()
            : null;

    return _PhoneFrame(
      accentColor: widget.accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.touch_app_rounded,
                  size: 17, color: widget.accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'tutorial.tryItTitle'.tr(),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: widget.accentColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'tutorial.demo.tapToTry'.tr(),
            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const Key('tutorial_demo_select_sample_1'),
                label: Text('tutorial.demo.selectSample1'.tr()),
                selected: _selectedSample == 1,
                onSelected: (_) => _selectSample(1),
              ),
              ChoiceChip(
                key: const Key('tutorial_demo_select_sample_2'),
                label: Text('tutorial.demo.selectSample2'.tr()),
                selected: _selectedSample == 2,
                onSelected: (_) => _selectSample(2),
              ),
            ],
          ),
          if (_selectedSample != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: Colors.grey.shade900,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  ActionChip(
                    key: const Key('tutorial_demo_action_copy'),
                    avatar: const Icon(Icons.copy_rounded, size: 15),
                    label: Text(
                      'tutorial.demo.actionCopy'.tr(),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () => _triggerAction('tutorial.demo.actionCopy'),
                  ),
                  ActionChip(
                    key: const Key('tutorial_demo_action_share'),
                    avatar: const Icon(Icons.share_rounded, size: 15),
                    label: Text(
                      'tutorial.demo.actionShare'.tr(),
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    onPressed: () =>
                        _triggerAction('tutorial.demo.actionShare'),
                  ),
                  ActionChip(
                    key: const Key('tutorial_demo_action_quick_note'),
                    backgroundColor: widget.accentColor,
                    labelStyle: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                    avatar: const Icon(
                      Icons.bolt_rounded,
                      size: 16,
                      color: Colors.amberAccent,
                    ),
                    label: Text('tutorial.demo.actionQuickNote'.tr()),
                    onPressed: () => _triggerAction(
                      'tutorial.demo.actionQuickNote',
                      openPreview: true,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_showQuickPreview && selectedText != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('tutorial_demo_added_preview'),
              padding: const EdgeInsetsDirectional.all(10),
              decoration: BoxDecoration(
                color: Colors.teal.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.teal.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    color: Colors.teal,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'tutorial.demo.addedPreview'.tr(),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.teal.shade800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$selectedText · ${'tutorial.demo.quickSampleTime'.tr()}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_lastAction != null && selectedText != null) ...[
            const SizedBox(height: 8),
            Text(
              '${_lastAction!.tr()}: $selectedText',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: widget.accentColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ShareLinkFlowMockup extends StatelessWidget {
  const _ShareLinkFlowMockup({
    required this.stepIndex,
    required this.accentColor,
  });

  final int stepIndex;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PillBadge(
            icon: Icons.public_rounded,
            label: 'tutorial.demo.linkSampleUrl'.tr(),
            color: accentColor,
          ),
          const SizedBox(height: 8),
          Center(
            child: Icon(
              Icons.arrow_downward_rounded,
              color: accentColor,
              size: 20,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsetsDirectional.all(10),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accentColor.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.bolt_rounded, color: accentColor, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'tutorial.demo.linkSampleNote'.tr(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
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

class _TappableLinkMockup extends StatefulWidget {
  const _TappableLinkMockup({required this.accentColor});

  final Color accentColor;

  @override
  State<_TappableLinkMockup> createState() => _TappableLinkMockupState();
}

class _TappableLinkMockupState extends State<_TappableLinkMockup> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: widget.accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'tutorial.demo.linkSampleNote'.tr(),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          InkWell(
            onTap: () => setState(() => _opened = !_opened),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              decoration: BoxDecoration(
                color: widget.accentColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: widget.accentColor),
              ),
              child: Row(
                children: [
                  Icon(Icons.open_in_new_rounded,
                      size: 16, color: widget.accentColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'tutorial.demo.linkSampleUrl'.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.underline,
                        color: widget.accentColor,
                      ),
                    ),
                  ),
                  if (_opened)
                    const Icon(Icons.check_circle_rounded,
                        size: 16, color: Colors.teal),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareImageSingleMockup extends StatelessWidget {
  const _ShareImageSingleMockup({required this.accentColor});

  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: accentColor,
      child: Row(
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  accentColor.withValues(alpha: 0.75),
                  Colors.orange.shade300,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(
              Icons.photo_rounded,
              color: Colors.white,
              size: 32,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PillBadge(
                  icon: Icons.photo_library_rounded,
                  label: 'tutorial.demo.galleryLabel'.tr(),
                  color: accentColor,
                ),
                const SizedBox(height: 6),
                Text(
                  'tutorial.demo.quickSampleTime'.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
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

class _ShareImageMultiMockup extends StatelessWidget {
  const _ShareImageMultiMockup({required this.accentColor});

  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final swatches = [
      accentColor,
      Colors.deepPurple,
      Colors.teal,
      Colors.amber.shade700,
    ];
    return _PhoneFrame(
      accentColor: accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: List.generate(
              swatches.length,
              (i) => Expanded(
                child: Padding(
                  padding: EdgeInsetsDirectional.only(end: i == 3 ? 0 : 6),
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: swatches[i].withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: swatches[i].withValues(alpha: 0.5),
                      ),
                    ),
                    child: Icon(
                      Icons.image_rounded,
                      color: swatches[i],
                      size: 20,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _PillBadge(
              icon: Icons.collections_rounded,
              label: 'tutorial.demo.multiCountLabel'.tr(),
              color: accentColor,
              filled: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetAddMockup extends StatelessWidget {
  const _WidgetAddMockup({
    required this.stepIndex,
    required this.accentColor,
  });

  final int stepIndex;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: accentColor,
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List.generate(
              4,
              (i) => Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  i == 1 ? Icons.touch_app_rounded : Icons.apps_rounded,
                  size: 18,
                  color: i == 1 ? accentColor : Colors.grey.shade600,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsetsDirectional.all(10),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: accentColor,
                width: stepIndex >= 2 ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.widgets_rounded, color: accentColor, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'tutorial.lessons.widget_what_is.s1Title'.tr(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  stepIndex >= 2
                      ? Icons.open_in_full_rounded
                      : Icons.drag_indicator_rounded,
                  color: accentColor,
                  size: 18,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetAnalogyMockup extends StatelessWidget {
  const _WidgetAnalogyMockup({required this.accentColor});

  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: accentColor,
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: Colors.amber.shade100,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.amber.shade600, width: 1.5),
            ),
            child: Icon(
              Icons.sticky_note_2_rounded,
              color: Colors.amber.shade900,
              size: 28,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'tutorial.lessons.widget_what_is.summary'.tr(),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InteractiveWidgetMainDemo extends StatefulWidget {
  const _InteractiveWidgetMainDemo({required this.accentColor});

  final Color accentColor;

  @override
  State<_InteractiveWidgetMainDemo> createState() =>
      _InteractiveWidgetMainDemoState();
}

class _InteractiveWidgetMainDemoState
    extends State<_InteractiveWidgetMainDemo> {
  bool _showPast = false;
  bool _isGrid = false;

  @override
  Widget build(BuildContext context) {
    final items = _showPast
        ? <String>['tutorial.demo.widgetSamplePast1'.tr()]
        : <String>[
            'tutorial.demo.widgetSample1'.tr(),
            'tutorial.demo.widgetSample2'.tr(),
          ];

    return _PhoneFrame(
      accentColor: widget.accentColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('tutorial_demo_widget_tab_active'),
                      label: Text(
                        'tutorial.demo.widgetTabActive'.tr(),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: !_showPast,
                      onSelected: (_) => setState(() => _showPast = false),
                    ),
                    ChoiceChip(
                      key: const Key('tutorial_demo_widget_tab_past'),
                      label: Text(
                        'tutorial.demo.widgetTabPast'.tr(),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      selected: _showPast,
                      onSelected: (_) => setState(() => _showPast = true),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: const Key('tutorial_demo_widget_layout_toggle'),
                tooltip: 'tutorial.demo.widgetToggleHint'.tr(),
                icon: Icon(
                  _isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
                  color: widget.accentColor,
                ),
                onPressed: () => setState(() => _isGrid = !_isGrid),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'tutorial.demo.widgetToggleHint'.tr(),
            style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 8),
          if (_isGrid)
            Row(
              key: const Key('tutorial_demo_widget_grid_view'),
              children: List.generate(
                items.length,
                (i) => Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      end: i == items.length - 1 ? 0 : 8,
                    ),
                    child: _WidgetNoteCard(
                      text: items[i],
                      accentColor: widget.accentColor,
                      compact: true,
                    ),
                  ),
                ),
              ),
            )
          else
            Column(
              key: const Key('tutorial_demo_widget_list_view'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 6),
                  _WidgetNoteCard(
                    text: items[i],
                    accentColor: widget.accentColor,
                  ),
                ],
              ],
            ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: const [
              Icon(Icons.edit_note_rounded, size: 18, color: Colors.teal),
              Icon(Icons.mic_rounded, size: 18, color: Colors.deepOrange),
              Icon(Icons.photo_rounded, size: 18, color: Colors.pinkAccent),
              Icon(Icons.link_rounded, size: 18, color: Colors.blue),
            ],
          ),
        ],
      ),
    );
  }
}

class _WidgetNoteCard extends StatelessWidget {
  const _WidgetNoteCard({
    required this.text,
    required this.accentColor,
    this.compact = false,
  });

  final String text;
  final Color accentColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsetsDirectional.all(compact ? 8 : 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accentColor.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          Icon(Icons.alarm_rounded, size: 16, color: accentColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              maxLines: compact ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WidgetQuickMiniMockup extends StatelessWidget {
  const _WidgetQuickMiniMockup({required this.accentColor});

  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return _PhoneFrame(
      accentColor: accentColor,
      child: Row(
        children: [
          Expanded(
            child: Text(
              'tutorial.demo.quickWidgetLabel'.tr(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accentColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.add_rounded,
              color: Colors.white,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}
