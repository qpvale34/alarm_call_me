import 'package:flutter/material.dart';

/// Small visible control with a full touch target, shared by the notes header.
class NoteHeaderButton extends StatelessWidget {
  const NoteHeaderButton({
    super.key,
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.selectedIcon,
    required this.isSelected,
    required this.onPressed,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final IconData selectedIcon;
  final bool isSelected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return SizedBox.square(
      dimension: kMinInteractiveDimension,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.scaffoldBackgroundColor,
              border: Border.all(
                color: isSelected
                    ? Colors.pinkAccent.withValues(alpha: 0.45)
                    : theme.colorScheme.onSurface.withValues(alpha: 0.08),
              ),
              boxShadow: isSelected
                  ? null
                  : [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: dark ? 0.35 : 0.10),
                        offset: const Offset(2, 2),
                        blurRadius: 4,
                      ),
                      BoxShadow(
                        color:
                            Colors.white.withValues(alpha: dark ? 0.05 : 0.75),
                        offset: const Offset(-2, -2),
                        blurRadius: 4,
                      ),
                    ],
            ),
          ),
          Positioned.fill(
            child: IconButton(
              key: buttonKey,
              tooltip: tooltip,
              iconSize: 18,
              color: isSelected
                  ? Colors.pinkAccent
                  : theme.colorScheme.onSurfaceVariant,
              isSelected: isSelected,
              icon: Icon(icon),
              selectedIcon: Icon(selectedIcon),
              onPressed: onPressed,
            ),
          ),
        ],
      ),
    );
  }
}
