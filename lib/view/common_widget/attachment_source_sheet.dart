import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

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
