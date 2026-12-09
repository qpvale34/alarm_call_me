import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  List<NoteModel> buildNotes() {
    return List<NoteModel>.generate(
      12,
      (i) => NoteModel(
        id: 'note-$i',
        title: 'Not Başlığı $i',
        textContent:
            '[ ] Madde A $i\n[ ] Madde B $i https://example.com/$i\n#etiket$i',
        contactId: 'caller-$i',
        contactName: 'Arayan $i',
        alarmTime: DateTime(2030, 1, 1 + i),
        alarmId: 100 + i,
      ),
    );
  }

  Future<void> pumpList(
    WidgetTester tester, {
    required List<NoteModel> notes,
    required bool grid,
  }) async {
    SharedPreferences.setMockInitialValues({'note_list_grid': grid});
    await tester.binding.setSurfaceSize(const Size(400, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
        child: MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.pink),
          ),
          home: Scaffold(
            body: NoteListContent(
              notes: notes,
              isActiveTab: true,
              emptyMessage: 'Aktif Not Yok',
              emptyDescription: '',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final grid in [false, true]) {
    testWidgets(
      'vertical drag on note text scrolls cleanly without stalling (grid: $grid)',
      (tester) async {
        final notes = buildNotes();
        await pumpList(tester, notes: notes, grid: grid);

        final firstText = find.descendant(
          of: find.byKey(const Key('note-0')),
          matching: find.byType(InteractiveNoteContent),
        );
        expect(firstText, findsOneWidget);

        final scrollable = find.byType(Scrollable).first;
        final initialOffset =
            tester.state<ScrollableState>(scrollable).position.pixels;
        expect(initialOffset, 0.0);

        await tester.drag(firstText, const Offset(0, -320));
        await tester.pumpAndSettle();

        final afterDown =
            tester.state<ScrollableState>(scrollable).position.pixels;
        expect(afterDown, greaterThan(150.0));
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'diagonal down-left and down-right drags scroll vertically and do not trigger swipe-to-delete (grid: $grid)',
      (tester) async {
        final notes = buildNotes();
        await pumpList(tester, notes: notes, grid: grid);

        final card0 = find.byKey(const Key('note-0'));
        final scrollable = find.byType(Scrollable).first;

        await tester.drag(card0, const Offset(-45, -160));
        await tester.pumpAndSettle();
        final afterDownLeft =
            tester.state<ScrollableState>(scrollable).position.pixels;
        expect(afterDownLeft, greaterThan(40.0));
        expect(find.byType(AlertDialog), findsNothing);

        final visibleCard = find.byType(InteractiveNoteContent).first;
        await tester.drag(visibleCard, const Offset(45, -160));
        await tester.pumpAndSettle();
        final afterDownRight =
            tester.state<ScrollableState>(scrollable).position.pixels;
        expect(afterDownRight, greaterThan(afterDownLeft));
        expect(find.byType(AlertDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'deliberate horizontal end-to-start swipe triggers delete confirmation dialog',
    (tester) async {
      final notes = buildNotes();
      await pumpList(tester, notes: notes, grid: false);

      final card0 = find.byKey(const Key('note-0'));
      expect(card0, findsOneWidget);

      await tester.drag(card0, const Offset(-240, 0));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('İptal'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(card0, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
