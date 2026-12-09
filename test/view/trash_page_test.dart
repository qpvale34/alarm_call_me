import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/trashed_note.dart';
import 'package:clock_analog/services/trash_preferences.dart';
import 'package:clock_analog/view/settings_view/trash_page.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';

class FakePreferences extends TrashPreferences {
  bool value = true;
  @override
  Future<bool> get enabled async => value;
  @override
  Future<void> setEnabled(bool enabled) async => value = enabled;
}

class FakeCubit extends NoteCubit {
  FakeCubit(this.items, {this.fixedLengthList = false});
  List<TrashedNote> items;
  final bool fixedLengthList;
  int restores = 0;
  int deletes = 0;
  int empties = 0;
  @override
  Future<List<TrashedNote>> getTrashedNotes() async =>
      fixedLengthList ? List<TrashedNote>.unmodifiable(items) : items;
  @override
  Future<bool> restoreTrashedNote(String id) async {
    restores++;
    return true;
  }

  @override
  Future<int> permanentlyDeleteTrashedNote(String id) async {
    deletes++;
    return 1;
  }

  @override
  Future<int> emptyTrash() async {
    empties++;
    return items.length;
  }
}

NoteModel note(String id) => NoteModel(
    id: id,
    title: 'Not $id',
    contactId: '',
    contactName: '',
    alarmTime: DateTime(2030),
    alarmId: 1);

void main() {
  testWidgets('trash entries and actions use opaque settings surfaces',
      (tester) async {
    const background = Color(0xFFE0E5EC);
    final colors = ColorScheme.fromSeed(seedColor: Colors.pinkAccent);
    final cubit =
        FakeCubit([TrashedNote(note: note('1'), deletedAt: DateTime(2026))]);
    await tester.pumpWidget(
      NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Colors.black),
        child: MaterialApp(
          theme: ThemeData(
            scaffoldBackgroundColor: background,
            colorScheme: colors,
          ),
          home: TrashPage(cubit: cubit, preferences: FakePreferences()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = tester.widget<Neumorphic>(find.ancestor(
      of: find.text('Not 1'),
      matching: find.byType(Neumorphic),
    ));
    expect(card.style?.color, background);
    final restore = tester.widget<NeumorphicButton>(find.ancestor(
      of: find.text('Geri yükle'),
      matching: find.byType(NeumorphicButton),
    ));
    expect(restore.style?.color, background);
    final delete = tester.widget<NeumorphicButton>(find.ancestor(
      of: find.text('Kalıcı sil'),
      matching: find.byType(NeumorphicButton),
    ));
    expect(
      delete.style?.color,
      Color.alphaBlend(colors.error.withValues(alpha: 0.10), background),
    );
  });

  testWidgets('cancel permanent delete preserves entry', (tester) async {
    final cubit =
        FakeCubit([TrashedNote(note: note('1'), deletedAt: DateTime(2026))]);
    await tester.pumpWidget(MaterialApp(
        home: TrashPage(cubit: cubit, preferences: FakePreferences())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kalıcı sil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('İptal'));
    await tester.pumpAndSettle();
    expect(find.text('Not 1'), findsOneWidget);
    expect(cubit.deletes, 0);
  });

  testWidgets('restore button is guarded against double tap', (tester) async {
    final cubit =
        FakeCubit([TrashedNote(note: note('1'), deletedAt: DateTime(2026))]);
    await tester.pumpWidget(MaterialApp(
        home: TrashPage(cubit: cubit, preferences: FakePreferences())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Geri yükle'));
    await tester.tap(find.text('Geri yükle'));
    await tester.pumpAndSettle();
    expect(cubit.restores, 1);
  });

  testWidgets('cancel disabling trash leaves preference enabled',
      (tester) async {
    final prefs = FakePreferences();
    final cubit =
        FakeCubit([TrashedNote(note: note('1'), deletedAt: DateTime(2026))]);
    await tester.pumpWidget(
        MaterialApp(home: TrashPage(cubit: cubit, preferences: prefs)));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.text('İptal'));
    await tester.pumpAndSettle();
    expect(prefs.value, isTrue);
    expect(find.text('Not 1'), findsOneWidget);
  });

  testWidgets('empty trash requires confirmation', (tester) async {
    final cubit =
        FakeCubit([TrashedNote(note: note('1'), deletedAt: DateTime(2026))]);
    await tester.pumpWidget(MaterialApp(
        home: TrashPage(cubit: cubit, preferences: FakePreferences())));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_sweep));
    await tester.pumpAndSettle();
    await tester.tap(find.text('İptal'));
    await tester.pumpAndSettle();
    expect(cubit.empties, 0);
    expect(find.text('Not 1'), findsOneWidget);
  });

  testWidgets('restore succeeds when getTrashedNotes returns fixed-length list',
      (tester) async {
    final cubit = FakeCubit(
      [TrashedNote(note: note('1'), deletedAt: DateTime(2026))],
      fixedLengthList: true,
    );
    await tester.pumpWidget(MaterialApp(
        home: TrashPage(cubit: cubit, preferences: FakePreferences())));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Geri yükle'));
    await tester.pumpAndSettle();

    expect(cubit.restores, 1);
    expect(find.text('Not 1'), findsNothing);
    expect(find.text('Not geri yüklendi.'), findsOneWidget);
    expect(find.text('İşlem başarısız.'), findsNothing);
  });

  testWidgets(
      'permanent delete succeeds when getTrashedNotes returns fixed-length list',
      (tester) async {
    final cubit = FakeCubit(
      [TrashedNote(note: note('1'), deletedAt: DateTime(2026))],
      fixedLengthList: true,
    );
    await tester.pumpWidget(MaterialApp(
        home: TrashPage(cubit: cubit, preferences: FakePreferences())));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Kalıcı sil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Onayla'));
    await tester.pumpAndSettle();

    expect(cubit.deletes, 1);
    expect(find.text('Not 1'), findsNothing);
    expect(find.text('Not kalıcı olarak silindi.'), findsOneWidget);
    expect(find.text('İşlem başarısız.'), findsNothing);
  });
}
