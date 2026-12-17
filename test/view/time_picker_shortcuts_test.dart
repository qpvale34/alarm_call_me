import 'package:clock_analog/view/common_widget/neumorphic_pickers.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('clock shortcuts set absolute time and wait for confirmation',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    TimeOfDay? selected;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            selected = await NeumorphicDateTimePicker.showTimePicker(
              context: context,
              initialTime: const TimeOfDay(hour: 17, minute: 43),
            );
          },
          child: const Text('Open'),
        ),
      )),
    ));
    for (final hour in [8, 10, 20, 22]) {
      selected = null;
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final target = find.text("${hour.toString().padLeft(2, '0')}:00");
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(selected, isNull);
      final confirm = find.byKey(const Key('time-picker-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(selected, TimeOfDay(hour: hour, minute: 0));
      expect(tester.takeException(), isNull);
    }
  });
}
