import 'package:clock_analog/utils/localization_utils.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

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

  @override
  Widget build(BuildContext context) {
    final resolvedTitle = title ??
        trOrFallback('note.infoBannerTitle', 'Notlarına ekleyebileceklerin:');
    final contentTypes = [
      {
        'icon': Icons.edit_note,
        'label': trOrFallback('note.infoFeatureText', 'Metin'),
        'color': Colors.blue,
      },
      {
        'icon': Icons.image_outlined,
        'label': trOrFallback('note.infoFeaturePhoto', 'Fotoğraf'),
        'color': Colors.green,
      },
      {
        'icon': Icons.videocam_outlined,
        'label': trOrFallback('note.infoFeatureVideo', 'Video'),
        'color': Colors.purple,
      },
      {
        'icon': Icons.mic_outlined,
        'label': trOrFallback('note.infoFeatureVoice', 'Ses kaydı'),
        'color': Colors.orange,
      },
      {
        'icon': Icons.music_note_outlined,
        'label': trOrFallback('note.infoFeatureAudio', 'Ses dosyası'),
        'color': Colors.pink,
      },
      {
        'icon': Icons.link_outlined,
        'label': trOrFallback('note.infoFeatureLink', 'Link ve YouTube'),
        'color': Colors.indigo,
      },
      {
        'icon': Icons.notifications_active_outlined,
        'label': trOrFallback('note.ringtone', 'Zil Sesi'),
        'color': Colors.red,
      },
    ];

    return Neumorphic(
      style: NeumorphicStyle(
        depth: 3,
        intensity: 0.6,
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
      ),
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
            children: contentTypes.map((type) {
              return Neumorphic(
                style: NeumorphicStyle(
                  depth: 2,
                  intensity: 0.5,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShape:
                      NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      type['icon'] as IconData,
                      size: 16,
                      color: type['color'] as Color,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      type['label'] as String,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.color
                            ?.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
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
                    trOrFallback('note.infoBannerTitle',
                        'Notlarına ekleyebileceklerin:'),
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
