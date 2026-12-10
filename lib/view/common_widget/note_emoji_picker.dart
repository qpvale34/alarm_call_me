import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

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
    final isDark = theme.brightness == Brightness.dark;
    final bgColor = theme.scaffoldBackgroundColor;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.55,
        child: Column(
          key: const Key('note_emoji_picker'),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
              child: Row(children: [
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
            ),
            const SizedBox(height: 6),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 64,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                ),
                itemCount: _emojis.length,
                itemBuilder: (context, index) {
                  final emoji = _emojis[index];
                  final borderRadius = BorderRadius.circular(14);
                  return Semantics(
                    label: 'noteInteractive.emojiChoice'.tr(args: [emoji]),
                    button: true,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: borderRadius,
                        border: Border.all(
                          color: (isDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.06),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: isDark ? 0.35 : 0.08,
                            ),
                            offset: const Offset(2, 2),
                            blurRadius: 5,
                          ),
                          BoxShadow(
                            color: Colors.white.withValues(
                              alpha: isDark ? 0.05 : 0.75,
                            ),
                            offset: const Offset(-2, -2),
                            blurRadius: 5,
                          ),
                        ],
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        borderRadius: borderRadius,
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey('note_emoji_$index'),
                          borderRadius: borderRadius,
                          onTap: () => Navigator.pop(context, emoji),
                          child: Center(
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 26),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
