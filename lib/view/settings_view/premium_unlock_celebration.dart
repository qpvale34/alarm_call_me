import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class PremiumUnlockCelebration extends StatefulWidget {
  const PremiumUnlockCelebration({super.key});

  @override
  State<PremiumUnlockCelebration> createState() =>
      _PremiumUnlockCelebrationState();
}

class _PremiumUnlockCelebrationState extends State<PremiumUnlockCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _confetti;
  bool _reducedMotion = false;

  @override
  void initState() {
    super.initState();
    _confetti = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (reduced == _reducedMotion &&
        (_confetti.isAnimating || _confetti.value > 0)) {
      return;
    }
    _reducedMotion = reduced;
    if (reduced) {
      _confetti.value = 1;
    } else if (!_confetti.isAnimating && _confetti.value == 0) {
      _confetti.forward();
    }
  }

  @override
  void dispose() {
    _confetti.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final surface = theme.scaffoldBackgroundColor;
    return Dialog(
      key: const Key('premium_unlock_celebration'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Neumorphic(
          style: NeumorphicStyle(
            depth: 8,
            intensity: 0.75,
            color: surface,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(26)),
          ),
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
          child: Semantics(
            liveRegion: true,
            label: 'premium.celebrationTitle'.tr(),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 42,
                    width: double.infinity,
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _confetti,
                        builder: (_, __) => CustomPaint(
                          painter: _ConfettiPainter(
                            progress: _confetti.value,
                            color: primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: primary.withValues(alpha: .28),
                          blurRadius: 22,
                          spreadRadius: 3,
                        ),
                      ],
                    ),
                    child: NeumorphicIconBadge(
                      icon: Icons.workspace_premium_rounded,
                      iconColor: primary,
                      size: 68,
                      iconSize: 38,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'premium.celebrationTitle'.tr(),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'premium.celebrationMessage'.tr(),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 18),
                  NeumorphicButton(
                    key: const Key('premium_unlock_celebration_close'),
                    onPressed: () => Navigator.maybePop(context),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 26,
                      vertical: 13,
                    ),
                    style: NeumorphicStyle(
                      color: primary,
                      depth: 3,
                      boxShape: NeumorphicBoxShape.roundRect(
                        BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      'premium.celebrationContinue'.tr(),
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()..style = PaintingStyle.fill;
    const particles = <({double x, double drift, double size, double phase})>[
      (x: .08, drift: -12, size: 5, phase: .02),
      (x: .2, drift: 16, size: 4, phase: .18),
      (x: .34, drift: -8, size: 6, phase: .32),
      (x: .5, drift: 12, size: 4, phase: .48),
      (x: .66, drift: -16, size: 5, phase: .64),
      (x: .8, drift: 10, size: 4, phase: .78),
      (x: .92, drift: -10, size: 6, phase: .9),
    ];
    for (var i = 0; i < particles.length; i++) {
      final particle = particles[i];
      final t = ((progress - particle.phase) / .72).clamp(0.0, 1.0);
      if (t == 0) continue;
      paint.color = Color.lerp(color, Colors.amber, i.isEven ? .35 : .7)!
          .withValues(alpha: (1 - t) * .9);
      final x = size.width * particle.x + particle.drift * t;
      final y = 12 + (size.height * .7) * t * t;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * (i.isEven ? 3 : -3));
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: particle.size,
            height: particle.size * 1.8,
          ),
          const Radius.circular(2),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
