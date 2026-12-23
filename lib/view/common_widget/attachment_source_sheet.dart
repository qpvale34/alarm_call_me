import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

import 'neumorphic_controls.dart';

Future<T?> showAttachmentSourceSheet<T>(
  BuildContext context, {
  required String title,
  required List<({T value, IconData icon, String label})> options,
  Widget? extraAction,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => Neumorphic(
      style: NeumorphicStyle(
        depth: 4,
        color: Theme.of(sheetContext).scaffoldBackgroundColor,
        boxShape: NeumorphicBoxShape.roundRect(
          const BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final option in options)
                    Flexible(
                      child: Semantics(
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              Navigator.pop(sheetContext, option.value),
                          child: Column(
                            children: [
                              Neumorphic(
                                style: NeumorphicStyle(
                                  boxShape: const NeumorphicBoxShape.circle(),
                                  depth: 4,
                                  color: Theme.of(sheetContext)
                                      .scaffoldBackgroundColor,
                                ),
                                padding: const EdgeInsets.all(16),
                                child: Icon(option.icon,
                                    size: 32, color: Colors.pinkAccent),
                              ),
                              const SizedBox(height: 8),
                              Text(option.label, textAlign: TextAlign.center),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (extraAction != null) ...[
                const SizedBox(height: 16),
                extraAction,
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    ),
  );
}

class AttachmentSourceButton extends StatelessWidget {
  const AttachmentSourceButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.detail,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    return NeumorphicButton(
      onPressed: onPressed,
      style: NeumorphicStyle(
        depth: 4,
        intensity: 0.6,
        color: Theme.of(context).scaffoldBackgroundColor,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
      ),
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          NeumorphicIconBadge(icon: icon, iconColor: Colors.pinkAccent),
          const SizedBox(width: 12),
          Expanded(child: Text(label)),
          if (detail != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                detail!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
          const SizedBox(width: 8),
          const Icon(Icons.arrow_drop_down, color: Colors.pinkAccent),
        ],
      ),
    );
  }
}
