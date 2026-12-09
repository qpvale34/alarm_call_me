import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

/// Raised surface for a group of controls on a settings page.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Neumorphic(
      style: NeumorphicStyle(
        color: Theme.of(context).scaffoldBackgroundColor,
        depth: 4,
        intensity: 0.65,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(18)),
      ),
      padding: padding,
      child: child,
    );
  }
}
