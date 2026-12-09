import 'premium_badge.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Non-interactive Neumorphic icon surface for labeled action buttons.
class NeumorphicIconBadge extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final double size;
  final double iconSize;
  final double depth;

  const NeumorphicIconBadge({
    super.key,
    required this.icon,
    this.iconColor,
    this.size = 28,
    this.iconSize = 16,
    this.depth = 2,
  });

  @override
  Widget build(BuildContext context) {
    return Neumorphic(
      style: NeumorphicStyle(
        depth: depth,
        intensity: 0.55,
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShape: const NeumorphicBoxShape.circle(),
      ),
      child: SizedBox(
        width: size,
        height: size,
        child: Center(child: Icon(icon, size: iconSize, color: iconColor)),
      ),
    );
  }
}

/// Small reusable Neumorphic icon control used by compact note/settings UI.
class NeumorphicIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Key? buttonKey;
  final Color? iconColor;
  final double size;
  final double iconSize;
  final double depth;
  final double radius;
  final bool isPremium;
  final EdgeInsets padding;

  const NeumorphicIconButton({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.buttonKey,
    this.iconColor,
    // The icon box plus default padding gives a compact 36dp control.
    this.size = 20,
    this.iconSize = 19,
    this.depth = 2,
    this.radius = 11,
    this.isPremium = false,
    this.padding = const EdgeInsets.all(8),
  });

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final child = NeumorphicButton(
      key: buttonKey,
      onPressed: onPressed,
      style: NeumorphicStyle(
        depth: depth,
        intensity: 0.55,
        color: surface,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(radius)),
      ),
      padding: padding,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );
    final marked = isPremium ? PremiumMarker(child: child) : child;
    return tooltip == null ? marked : Tooltip(message: tooltip!, child: marked);
  }
}

/// A label-free, accessible color choice for personalization controls.
class NeumorphicColorSwatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback? onTap;
  final String? tooltip;
  final Key? buttonKey;
  final double size;

  const NeumorphicColorSwatch({
    super.key,
    required this.color,
    this.selected = false,
    this.onTap,
    this.tooltip,
    this.buttonKey,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final child = NeumorphicButton(
      key: buttonKey,
      onPressed: onTap,
      style: NeumorphicStyle(
        depth: selected ? -2 : 2,
        intensity: 0.55,
        color: surface,
        boxShape: const NeumorphicBoxShape.circle(),
        border: NeumorphicBorder(
          color: color.withValues(alpha: selected ? 0.85 : 0.35),
          width: selected ? 1.5 : 1,
        ),
      ),
      padding: const EdgeInsets.all(5),
      child: Container(
        width: size - 10,
        height: size - 10,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.85)),
        ),
        child: selected
            ? const Icon(Icons.check, size: 14, color: Colors.white)
            : null,
      ),
    );
    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}
