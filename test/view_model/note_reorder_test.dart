import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reorder changes display order and persists IDs without changing alarms',
      () async {
    SharedPreferences.setMockInitialValues({});
    final cubit = NoteCubit();
    addTearDown(cubit.close);
    final now = DateTime.now();
    final notes = List.generate(
      3,
      (index) => NoteModel(
        id: '$index',
        title: '$index',
        contactId: 'contact',
        contactName: '',
        alarmTime: now.add(Duration(days: index + 1)),
        alarmId: index + 1,
      ),
    );
    cubit.notes.addAll(notes);
    expect(cubit.activeNotes.map((note) => note.id), ['0', '1', '2']);

    await cubit.reorderNotes('2', '0');

    expect(cubit.activeNotes.map((note) => note.id), ['2', '0', '1']);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getStringList('note_manual_order'), ['2', '0', '1']);
    expect(cubit.notes.map((note) => note.alarmId), [1, 2, 3]);
    await cubit.reorderNotes('missing', '0');
    expect(cubit.activeNotes.map((note) => note.id), ['2', '0', '1']);
  });
}
