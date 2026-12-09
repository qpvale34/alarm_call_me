import 'package:clock_analog/view/note_view/note_editor_time_presets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('preset switches are mutually exclusive', (tester) async {
    var morning = true;
    var evening = false;

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          home: Scaffold(
            body: NoteEditorTimePresets(
              morningSelected: morning,
              eveningSelected: evening,
              onMorningChanged: (value) => setState(() {
                morning = value;
                if (value) evening = false;
              }),
              onEveningChanged: (value) => setState(() {
                evening = value;
                if (value) morning = false;
              }),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('note_editor_evening_preset')));
    await tester.pump();

    expect(morning, isFalse);
    expect(evening, isTrue);
  });
}
