import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final grid in [false, true]) {
    testWidgets('moving a card preserves preview state (grid: $grid)',
        (tester) async {
      SharedPreferences.setMockInitialValues({'note_list_grid': grid});
      await tester.binding.setSurfaceSize(const Size(800, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      NoteModel note(String id) => NoteModel(
            id: id,
            title: id,
            textContent: 'Preview for $id',
            contactId: 'caller',
            contactName: 'Caller',
            alarmTime: DateTime(2030),
            alarmId: 1,
          );

      Future<void> pumpNotes(List<NoteModel> notes) async {
        await tester.pumpWidget(
          NeumorphicTheme(
            child: MaterialApp(
              home: Scaffold(
                body: NoteListContent(
                  notes: notes,
                  isActiveTab: true,
                  emptyMessage: '',
                  emptyDescription: '',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      final first = note('first');
      final second = note('second');
      Finder preview(String id) => find.descendant(
            of: find.byKey(Key(id)),
            matching: find.byType(InteractiveNoteContent),
          );

      await pumpNotes([first, second]);
      final firstState = tester.state(preview(first.id));
      final secondState = tester.state(preview(second.id));

      await pumpNotes([second, first]);
      expect(tester.state(preview(first.id)), same(firstState));
      expect(tester.state(preview(second.id)), same(secondState));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('grid cards share a height and use larger caller images', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({'note_list_grid': true});

    NoteModel note(String id, String text) => NoteModel(
          id: id,
          title: id,
          textContent: text,
          contactId: 'caller',
          contactName: 'Caller',
          alarmTime: DateTime(2027),
          alarmId: 1,
        );

    await tester.pumpWidget(
      NeumorphicTheme(
        child: MaterialApp(
          home: Scaffold(
            body: NoteListContent(
              notes: [
                note('short', 'A short reminder.'),
                note('long', List.filled(24, 'A longer reminder.').join('\n')),
              ],
              isActiveTab: true,
              emptyMessage: '',
              emptyDescription: '',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final short = find.byKey(const Key('short'));
    final long = find.byKey(const Key('long'));
    expect(tester.getSize(short).height, tester.getSize(long).height);
    expect(tester.getSize(short).height, lessThanOrEqualTo(300));
    expect(
      tester.getSize(
        find.descendant(of: short, matching: find.byType(Image)).first,
      ),
      const Size(40, 40),
    );
    expect(find.text('note.deliverySwitchHelp'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty note surface follows the active material surface color', (
    tester,
  ) async {
    const lightSurface = Color(0xFFE0E5EC);
    const darkSurface = Color(0xFF2C3E50);

    Future<void> pumpWithSurface(Color surface) {
      return tester.pumpWidget(
        NeumorphicTheme(
          theme: NeumorphicThemeData(baseColor: surface),
          child: MaterialApp(
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.pink)
                  .copyWith(surface: surface),
            ),
            home: const Scaffold(
              body: NoteListContent(
                notes: [],
                isActiveTab: true,
                emptyMessage: 'Aktif Not Yok',
                emptyDescription: 'Yeni bir not ekleyerek başlayın.',
              ),
            ),
          ),
        ),
      );
    }

    await pumpWithSurface(lightSurface);
    var card = tester.widget<Neumorphic>(find.byType(Neumorphic).first);
    expect(card.style?.color, lightSurface);

    await pumpWithSurface(darkSurface);
    await tester.pumpAndSettle();
    card = tester.widget<Neumorphic>(find.byType(Neumorphic).first);
    expect(card.style?.color, darkSurface);
  });

  testWidgets('past notes do not show a resume action', (tester) async {
    final imported = NoteModel(
      id: 'imported',
      title: 'Imported note',
      contactId: 'caller',
      contactName: 'Caller',
      alarmTime: DateTime.now().subtract(const Duration(days: 1)),
      isEnabled: false,
      alarmId: 1,
    );
    await tester.pumpWidget(
      NeumorphicTheme(
        child: MaterialApp(
          home: Scaffold(
            body: NoteListContent(
              notes: [imported],
              isActiveTab: false,
              emptyMessage: '',
              emptyDescription: '',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Imported note'), findsOneWidget);
    expect(find.byKey(const ValueKey('note-enable-imported')), findsNothing);
  });
}
