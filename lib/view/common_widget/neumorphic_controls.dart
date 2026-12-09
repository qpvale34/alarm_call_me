import 'package:flutter/material.dart';

import 'premium_badge.dart';

List<BoxShadow> _softDualShadows(
  BuildContext context,
  double depth, {
  bool pressed = false,
}) {
  if (depth <= 0 && !pressed) return const <BoxShadow>[];
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final d = depth.abs().clamp(0.5, 4.0);
  if (pressed) {
    return [
      BoxShadow(
        color: isDark
            ? Colors.black.withValues(alpha: 0.35)
            : Colors.black.withValues(alpha: 0.10),
        offset: Offset(0, d * 0.5),
        blurRadius: d * 1.5,
      ),
    ];
  }
  return [
    BoxShadow(
      color: isDark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.85),
      offset: Offset(-d, -d),
      blurRadius: d * 2,
    ),
    BoxShadow(
      color: isDark
          ? Colors.black.withValues(alpha: 0.45)
          : Colors.black.withValues(alpha: 0.14),
      offset: Offset(d, d),
      blurRadius: d * 2,
    ),
  ];
}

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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        shape: BoxShape.circle,
        boxShadow: _softDualShadows(context, depth),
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
    final borderRadius = BorderRadius.circular(radius);
    final content = Padding(
      padding: padding,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(icon, size: iconSize, color: iconColor),
        ),
      ),
    );
    final interactive = onPressed == null
        ? content
        : Material(
            type: MaterialType.transparency,
            borderRadius: borderRadius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: borderRadius,
              onTap: onPressed,
              child: content,
            ),
          );
    final child = DecoratedBox(
      key: buttonKey,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: borderRadius,
        boxShadow: _softDualShadows(context, depth),
      ),
      child: interactive,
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
    final swatch = Padding(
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
    final interactive = onTap == null
        ? swatch
        : Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: swatch,
            ),
          );
    final child = DecoratedBox(
      key: buttonKey,
      decoration: BoxDecoration(
        color: surface,
        shape: BoxShape.circle,
        border: Border.all(
          color: color.withValues(alpha: selected ? 0.85 : 0.35),
          width: selected ? 1.5 : 1,
        ),
        boxShadow: _softDualShadows(
          context,
          selected ? 1 : 2,
          pressed: selected,
        ),
      ),
      child: interactive,
    );
    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}
