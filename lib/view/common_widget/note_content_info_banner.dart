import 'package:clock_analog/utils/localization_utils.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class _FeatureSpec {
  final IconData icon;
  final String translationKey;
  final String fallbackLabel;
  final Color color;

  const _FeatureSpec({
    required this.icon,
    required this.translationKey,
    required this.fallbackLabel,
    required this.color,
  });
}

/// Reusable informational banner showing available note content types
class NoteContentInfoBanner extends StatelessWidget {
  final String? title;
  final bool showDismiss;
  final VoidCallback? onDismiss;

  const NoteContentInfoBanner({
    super.key,
    this.title,
    this.showDismiss = false,
    this.onDismiss,
  });

  static const List<_FeatureSpec> _featureSpecs = [
    _FeatureSpec(
      icon: Icons.edit_note,
      translationKey: 'note.infoFeatureText',
      fallbackLabel: 'Metin',
      color: Colors.blue,
    ),
    _FeatureSpec(
      icon: Icons.image_outlined,
      translationKey: 'note.infoFeaturePhoto',
      fallbackLabel: 'Fotoğraf',
      color: Colors.green,
    ),
    _FeatureSpec(
      icon: Icons.videocam_outlined,
      translationKey: 'note.infoFeatureVideo',
      fallbackLabel: 'Video',
      color: Colors.purple,
    ),
    _FeatureSpec(
      icon: Icons.mic_outlined,
      translationKey: 'note.infoFeatureVoice',
      fallbackLabel: 'Ses kaydı',
      color: Colors.orange,
    ),
    _FeatureSpec(
      icon: Icons.music_note_outlined,
      translationKey: 'note.infoFeatureAudio',
      fallbackLabel: 'Ses dosyası',
      color: Colors.pink,
    ),
    _FeatureSpec(
      icon: Icons.link_outlined,
      translationKey: 'note.infoFeatureLink',
      fallbackLabel: 'Link ve YouTube',
      color: Colors.indigo,
    ),
    _FeatureSpec(
      icon: Icons.notifications_active_outlined,
      translationKey: 'note.ringtone',
      fallbackLabel: 'Zil Sesi',
      color: Colors.red,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final resolvedTitle = title ??
        trOrFallback('note.infoBannerTitle', 'Notlarına ekleyebileceklerin:',
            context: context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scaffoldBg = Theme.of(context).scaffoldBackgroundColor;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: scaffoldBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.06),
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.35)
                : Colors.black.withValues(alpha: 0.08),
            offset: const Offset(0, 3),
            blurRadius: 8,
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Colors.pinkAccent, Colors.deepOrange],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.lightbulb_outline,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    resolvedTitle,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).textTheme.bodyLarge?.color,
                    ),
                  ),
                ),
                if (showDismiss)
                  GestureDetector(
                    onTap: onDismiss,
                    child: Icon(
                      Icons.close,
                      size: 20,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.5),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _featureSpecs.map((spec) {
                final label = trOrFallback(
                    spec.translationKey, spec.fallbackLabel,
                    context: context);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: scaffoldBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.black.withValues(alpha: 0.04),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: isDark
                            ? Colors.black.withValues(alpha: 0.25)
                            : Colors.black.withValues(alpha: 0.05),
                        offset: const Offset(0, 2),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          spec.icon,
                          size: 16,
                          color: spec.color,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.color
                                ?.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

/// Editor help stays collapsed until the user explicitly opens it.
class CollapsibleNoteContentInfoBanner extends StatefulWidget {
  const CollapsibleNoteContentInfoBanner({super.key});

  @override
  State<CollapsibleNoteContentInfoBanner> createState() =>
      _CollapsibleNoteContentInfoBannerState();
}

class _CollapsibleNoteContentInfoBannerState
    extends State<CollapsibleNoteContentInfoBanner> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: _expanded,
          child: NeumorphicButton(
            key: const Key('note_editor_info_toggle'),
            onPressed: () => setState(() => _expanded = !_expanded),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            style: NeumorphicStyle(
              color: theme.scaffoldBackgroundColor,
              depth: _expanded ? -2 : 3,
              intensity: 0.6,
              boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    trOrFallback(
                        'note.infoBannerTitle', 'Notlarına ekleyebileceklerin:',
                        context: context),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(_expanded ? Icons.expand_less : Icons.expand_more,
                    color: theme.colorScheme.onSurface),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _expanded
              ? Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: NoteContentInfoBanner(
                    showDismiss: true,
                    onDismiss: () => setState(() => _expanded = false),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
