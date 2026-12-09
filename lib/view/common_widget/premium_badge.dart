import 'package:clock_analog/services/premium_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// A gold emblem identifying paid features until Premium is unlocked.
class PremiumBadge extends StatelessWidget {
  const PremiumBadge({super.key, this.size = 18, this.service});
  final PremiumService? service;
  final double size;

  @override
  Widget build(BuildContext context) {
    final premium = service ?? PremiumService.instance;
    return ListenableBuilder(
      listenable: premium,
      builder: (context, _) =>
          premium.unlocked ? const SizedBox.shrink() : _buildEmblem(context),
    );
  }

  Widget _buildEmblem(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      label: 'premium.badgeLabel'.tr(),
      image: true,
      child: Tooltip(
        message: 'premium.badgeLabel'.tr(),
        child: ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? const [Color(0xFF695324), Color(0xFF473715)]
                    : const [Color(0xFFFFF3C4), Color(0xFFFFDE82)],
              ),
              border: Border.all(
                color: dark ? const Color(0xFFD5AF57) : const Color(0xFFD8B358),
                width: 0.6,
              ),
              boxShadow: [
                BoxShadow(
                  color:
                      dark ? const Color(0xFF8A713D) : const Color(0xFFFFF9E6),
                  offset: const Offset(-1, -1),
                  blurRadius: 2,
                ),
                BoxShadow(
                  color:
                      dark ? const Color(0xFF302610) : const Color(0xFFBDA36B),
                  offset: const Offset(1, 1),
                  blurRadius: 2,
                ),
              ],
            ),
            child: SizedBox.square(
              dimension: size,
              child: Center(
                child: Icon(Icons.workspace_premium_rounded,
                    size: size * 0.7,
                    color: dark
                        ? const Color(0xFFFFDF80)
                        : const Color(0xFF8C5D08)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps the original control's layout and hit target unchanged.
class PremiumMarker extends StatelessWidget {
  const PremiumMarker(
      {super.key, required this.child, this.badgeSize = 14, this.service});
  final Widget child;
  final double badgeSize;
  final PremiumService? service;

  @override
  Widget build(BuildContext context) {
    final premium = service ?? PremiumService.instance;
    return ListenableBuilder(
      listenable: premium,
      builder: (context, _) => premium.unlocked
          ? child
          : Semantics(
              label: 'premium.badgeLabel'.tr(),
              child: Stack(
                children: [
                  child,
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                          child:
                              PremiumBadge(size: badgeSize, service: premium)),
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class PremiumLabel extends StatelessWidget {
  const PremiumLabel({super.key, required this.child, this.service});
  final Widget child;
  final PremiumService? service;

  @override
  Widget build(BuildContext context) {
    final premium = service ?? PremiumService.instance;
    return ListenableBuilder(
      listenable: premium,
      builder: (context, _) => premium.unlocked
          ? child
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: child),
                const SizedBox(width: 6),
                PremiumBadge(service: premium),
              ],
            ),
    );
  }
}
