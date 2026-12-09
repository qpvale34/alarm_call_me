import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

import 'neumorphic_controls.dart';

/// A small offline palette; inserts standard Unicode into the existing note.
Future<String?> showNoteEmojiPicker(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => const _NoteEmojiPicker(),
  );
}

class _NoteEmojiPicker extends StatelessWidget {
  const _NoteEmojiPicker();

  static const _emojis = [
    '😀',
    '😊',
    '😍',
    '🥰',
    '😎',
    '🤔',
    '😂',
    '🥳',
    '👍',
    '👏',
    '🙏',
    '💪',
    '❤️',
    '💛',
    '💚',
    '💙',
    '⭐',
    '✨',
    '🔥',
    '🎉',
    '✅',
    '❗',
    '❓',
    '💡',
    '📌',
    '📝',
    '📅',
    '⏰',
    '🔔',
    '🎯',
    '💼',
    '📚',
    '🏠',
    '🛒',
    '💊',
    '💧',
    '☕',
    '🍽️',
    '🎂',
    '🎁',
    '📞',
    '💬',
    '📷',
    '🎵',
    '🚗',
    '✈️',
    '🌞',
    '🌙',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.55,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            key: const Key('note_emoji_picker'),
            children: [
              Row(children: [
                NeumorphicIconBadge(
                  icon: Icons.emoji_emotions_outlined,
                  iconColor: theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('noteInteractive.emojiPickerTitle'.tr(),
                        style: theme.textTheme.titleMedium)),
                NeumorphicIconButton(
                  buttonKey: const Key('note_emoji_close'),
                  icon: Icons.close_rounded,
                  tooltip: 'noteInteractive.emojiClose'.tr(),
                  onPressed: () => Navigator.pop(context),
                ),
              ]),
              const SizedBox(height: 16),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 64,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemCount: _emojis.length,
                  itemBuilder: (context, index) {
                    final emoji = _emojis[index];
                    return Semantics(
                      label: 'noteInteractive.emojiChoice'.tr(args: [emoji]),
                      button: true,
                      child: NeumorphicButton(
                        key: ValueKey('note_emoji_$index'),
                        padding: EdgeInsets.zero,
                        style: NeumorphicStyle(
                          color: theme.scaffoldBackgroundColor,
                          depth: 3,
                          intensity: 0.6,
                          boxShape: NeumorphicBoxShape.roundRect(
                              BorderRadius.circular(14)),
                        ),
                        onPressed: () => Navigator.pop(context, emoji),
                        child: Center(
                            child: Text(emoji,
                                style: const TextStyle(fontSize: 26))),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
