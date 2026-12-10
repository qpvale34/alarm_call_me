import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:flutter/services.dart';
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

  testWidgets(
    'grid mode renders compact footer buttons for short, long, and empty notes without add-task overflow, while list mode keeps add-task',
    (tester) async {
      final mixedNotes = <NoteModel>[
        NoteModel(
          id: 'short-note',
          title: 'Kısa Not',
          textContent: 'Tek satır kısa içerik',
          contactId: 'c1',
          contactName: 'Kişi 1',
          alarmTime: DateTime(2030, 1, 1),
          alarmId: 201,
        ),
        NoteModel(
          id: 'long-note',
          title: 'Uzun Liste Notu',
          textContent:
              '[ ] Madde 1\n[ ] Madde 2\n[ ] Madde 3\n[ ] Madde 4\n[ ] Madde 5\nEk detay satırı burada',
          contactId: 'c2',
          contactName: 'Kişi 2',
          alarmTime: DateTime(2030, 1, 2),
          alarmId: 202,
        ),
        NoteModel(
          id: 'empty-note',
          title: 'İçeriksiz Başlık',
          textContent: null,
          contactId: 'c3',
          contactName: 'Kişi 3',
          alarmTime: DateTime(2030, 1, 3),
          alarmId: 203,
        ),
      ];

      await pumpList(tester, notes: mixedNotes, grid: true);

      for (final note in mixedNotes) {
        expect(
          find.byKey(Key('grid_note_show_more_${note.id}')),
          findsOneWidget,
        );
        expect(
          find.byKey(Key('grid_note_copy_${note.id}')),
          findsOneWidget,
        );
      }
      expect(
        find.byKey(const Key('interactive_note_add_task_btn')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await pumpList(tester, notes: mixedNotes, grid: false);
      expect(
        find.byKey(const Key('interactive_note_add_task_btn')),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'grid mode copy button copies content with SnackBar and show more opens full content bottom sheet',
    (tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copiedText =
              (call.arguments as Map<dynamic, dynamic>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final notes = <NoteModel>[
        NoteModel(
          id: 'long-note',
          title: 'Alışveriş Listesi',
          textContent:
              '[ ] Madde 1\n[ ] Madde 2\n[ ] Madde 3\n[ ] Madde 4\nTam içerik satırı sonu',
          contactId: 'c1',
          contactName: 'Market',
          alarmTime: DateTime(2030, 1, 1),
          alarmId: 301,
        ),
      ];

      await pumpList(tester, notes: notes, grid: true);

      await tester.tap(find.byKey(const Key('grid_note_copy_long-note')));
      await tester.pumpAndSettle();

      expect(copiedText, contains('Tam içerik satırı sonu'));
      expect(find.byType(SnackBar), findsOneWidget);

      await tester.tap(find.byKey(const Key('grid_note_show_more_long-note')));
      await tester.pumpAndSettle();

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.textContaining('Tam içerik satırı sonu'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow phone 2-column grid with image attachments verifies action buttons fit within card bounds and action row scroll padding',
    (tester) async {
      SharedPreferences.setMockInitialValues({'note_list_grid': true});
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final note = NoteModel(
        id: 'img-note-1',
        title: 'Görsel Not',
        textContent: 'Fotoğraf eki mevcut',
        contactId: 'c1',
        contactName: 'Ahmet',
        alarmTime: DateTime(2030, 5, 10, 14, 30),
        alarmId: 999,
        imagePaths: ['assets/images/manager.webp'],
      );

      await tester.pumpWidget(
        NeumorphicTheme(
          theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
          child: MaterialApp(
            home: Scaffold(
              body: NoteListContent(
                notes: [note],
                isActiveTab: true,
                emptyMessage: 'Aktif Not Yok',
                emptyDescription: '',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final cardFinder = find.byKey(const Key('img-note-1'));
      expect(cardFinder, findsOneWidget);
      final cardRect = tester.getRect(cardFinder);

      for (final btnKey in [
        'calendar_note_btn_img-note-1',
        'share_note_btn_img-note-1',
        'note_color_btn_img-note-1',
        'image_note_btn_img-note-1',
      ]) {
        expect(find.byKey(Key(btnKey)), findsOneWidget);
        final btnRect = tester.getRect(find.byKey(Key(btnKey)));
        expect(btnRect.left >= cardRect.left, isTrue,
            reason: '$btnKey left overflow');
        expect(btnRect.right <= cardRect.right, isTrue,
            reason: '$btnKey right overflow');
      }

      final sv = tester.widget<SingleChildScrollView>(
        find
            .descendant(
              of: cardFinder,
              matching: find.byType(SingleChildScrollView),
            )
            .last,
      );
      expect(sv.padding, const EdgeInsets.fromLTRB(4, 4, 4, 6));
      expect(tester.takeException(), isNull);
    },
  );
}
