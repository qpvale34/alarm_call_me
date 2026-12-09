import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class SloganWidget extends StatelessWidget {
  const SloganWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      child: Neumorphic(
        style: NeumorphicStyle(
          depth: -3,
          intensity: 0.5,
          color: Theme.of(context).scaffoldBackgroundColor,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              "Not Asistanı",
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.pinkAccent,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.record_voice_over, color: Colors.blue, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    "Aldığınız notlarınızı not asistanı sizi arayarak size hatırlatsın, notunuzu size okusun.",
                    style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.color
                          ?.withValues(alpha: 0.8),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(width: 12),
                Icon(Icons.phone_in_talk, color: Colors.green, size: 24),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
