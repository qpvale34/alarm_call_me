import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('icon-only Neumorphic control keeps its icon and callback',
      (tester) async {
    var pressed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NeumorphicIconButton(
            icon: Icons.share_rounded,
            onPressed: () => pressed = true,
          ),
        ),
      ),
    );

    expect(find.byIcon(Icons.share_rounded), findsOneWidget);
    expect(find.byType(Text), findsNothing);
    await tester.tap(find.byIcon(Icons.share_rounded));
    await tester.pump(const Duration(milliseconds: 150));
    expect(pressed, isTrue);
  });

  testWidgets('color choice is a label-free Neumorphic swatch', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NeumorphicColorSwatch(
            color: Colors.indigo,
            onTap: () => selected = true,
          ),
        ),
      ),
    );

    expect(find.byType(Text), findsNothing);
    await tester.tap(find.byType(NeumorphicColorSwatch));
    await tester.pump(const Duration(milliseconds: 150));
    expect(selected, isTrue);
  });
}
