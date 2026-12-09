import 'package:clock_analog/utils/localization_utils.dart';
import 'package:flutter/material.dart';

class CallExitDialog extends StatelessWidget {
  const CallExitDialog({super.key});

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const CallExitDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF2C2C2C) : const Color(0xFFE0E5EC),
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: isDark
                  ? Colors.black.withValues(alpha: 0.5)
                  : Colors.black.withValues(alpha: 0.1),
              offset: const Offset(8, 8),
              blurRadius: 15,
            ),
            BoxShadow(
              color: isDark
                  ? Colors.white.withValues(alpha: 0.05)
                  : Colors.white.withValues(alpha: 0.8),
              offset: const Offset(-8, -8),
              blurRadius: 15,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.exit_to_app,
              size: 48,
              color: isDark ? Colors.redAccent : Colors.red.shade600,
            ),
            const SizedBox(height: 16),
            Text(
              trOrFallback(
                'call.exitConfirmTitle',
                'Uygulamadan çıkılsın mı?',
              ),
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.white : Colors.black87,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _buildNeumorphicButton(
                    context: context,
                    label: trOrFallback('call.cancel', 'İptal'),
                    onPressed: () => Navigator.of(context).pop(false),
                    isDark: isDark,
                    isPrimary: false,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _buildNeumorphicButton(
                    context: context,
                    label: trOrFallback('call.ok', 'Tamam'),
                    onPressed: () => Navigator.of(context).pop(true),
                    isDark: isDark,
                    isPrimary: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNeumorphicButton({
    required BuildContext context,
    required String label,
    required VoidCallback onPressed,
    required bool isDark,
    required bool isPrimary,
  }) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        decoration: BoxDecoration(
          gradient: isPrimary
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [
                          Colors.redAccent.shade400,
                          Colors.redAccent.shade700,
                        ]
                      : [
                          Colors.red.shade500,
                          Colors.red.shade700,
                        ],
                )
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? [
                          const Color(0xFF323232),
                          const Color(0xFF282828),
                        ]
                      : [
                          const Color(0xFFE6EBF0),
                          const Color(0xFFD8DDE5),
                        ],
                ),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: isPrimary
                  ? (isDark
                      ? Colors.black.withValues(alpha: 0.6)
                      : Colors.red.shade900.withValues(alpha: 0.4))
                  : (isDark
                      ? Colors.black.withValues(alpha: 0.5)
                      : Colors.black.withValues(alpha: 0.15)),
              offset: const Offset(6, 6),
              blurRadius: 12,
              spreadRadius: 0,
            ),
            BoxShadow(
              color: isPrimary
                  ? (isDark
                      ? Colors.redAccent.shade200.withValues(alpha: 0.1)
                      : Colors.red.shade300.withValues(alpha: 0.3))
                  : (isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.9)),
              offset: const Offset(-6, -6),
              blurRadius: 12,
              spreadRadius: 0,
            ),
          ],
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: isPrimary
                ? Colors.white
                : (isDark
                    ? Colors.white.withValues(alpha: 0.95)
                    : Colors.black87),
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}
