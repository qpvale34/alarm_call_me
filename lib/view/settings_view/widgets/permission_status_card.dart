import 'package:clock_analog/utils/localization_utils.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class PermissionStatusCard extends StatelessWidget {
  final String title;
  final String description;
  final bool? isGranted;
  final IconData icon;
  final Future<void> Function()? onGrant;
  final Future<void> Function()? onManage;
  final bool showStatusLabel;
  final String? statusLabel;

  const PermissionStatusCard({
    super.key,
    required this.title,
    required this.description,
    required this.isGranted,
    required this.icon,
    this.onGrant,
    this.onManage,
    this.showStatusLabel = false,
    this.statusLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final background = theme.scaffoldBackgroundColor;
    final (status, statusIcon, statusColor) = switch (isGranted) {
      true => ('alarm_health_granted', Icons.check_circle, Colors.green),
      false => ('alarm_health_missing', Icons.warning, Colors.orange),
      null => ('alarm_health_unknown', Icons.help_outline, theme.hintColor),
    };
    final action = onManage ?? (isGranted == false ? onGrant : null);
    final visibleStatus = statusLabel ?? status.tr();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Neumorphic(
        style: NeumorphicStyle(
          depth: 4,
          intensity: 0.65,
          color: background,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
        ),
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Neumorphic(
              style: NeumorphicStyle(
                depth: 3,
                intensity: 0.70,
                surfaceIntensity: 0.25,
                shape: NeumorphicShape.convex,
                color: background,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(13),
                ),
                border: NeumorphicBorder(
                  color: statusColor.withValues(alpha: 0.26),
                  width: 1.0,
                ),
              ),
              child: SizedBox(
                width: 50,
                height: 50,
                child: Center(
                  child: Icon(
                    icon,
                    color: statusColor,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: theme.textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Tooltip(
                        message: visibleStatus,
                        child: Icon(statusIcon, color: statusColor, size: 16),
                      ),
                    ],
                  ),
                  if (showStatusLabel || statusLabel != null)
                    Text(
                      visibleStatus,
                      style: theme.textTheme.labelMedium,
                    ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: theme.textTheme.bodySmall,
                  ),
                  if (action != null) ...[
                    const SizedBox(height: 8),
                    NeumorphicButton(
                      onPressed: action,
                      style: NeumorphicStyle(
                        depth: 4,
                        intensity: 0.6,
                        color: background,
                        boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(8),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Text(
                        onManage == null
                            ? trOrFallback('permissions.grant', 'İzin Ver')
                            : 'permissions.manage'.tr(),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
