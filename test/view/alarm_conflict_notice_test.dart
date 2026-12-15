import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/view/note_view/alarm_conflict_notice.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

class _NotesCubit extends NoteCubit {
  _NotesCubit(this.notes);

  @override
  final List<NoteModel> notes;
}

NoteModel _note(String id, DateTime time) => NoteModel(
      id: id,
      title: id,
      contactId: '',
      contactName: '',
      alarmTime: time,
      alarmId: id.hashCode,
    );

final _time = DateTime(DateTime.now().year + 1, 12, 15, 9);

Widget _subject(List<NoteModel> notes, {String? noteId}) =>
    BlocProvider<NoteCubit>(
      create: (_) => _NotesCubit(notes),
      child: MaterialApp(
        home: Scaffold(
          body: AlarmConflictNotice(
            alarmTime: _time,
            noteId: noteId,
          ),
        ),
      ),
    );

void main() {
  testWidgets('shows notice for another note at the same alarm minute',
      (tester) async {
    await tester.pumpWidget(
        _subject([_note('other', _time.add(const Duration(seconds: 30)))]));
    expect(find.byKey(const Key('alarm-conflict-notice')), findsOneWidget);
  });

  testWidgets('hides notice when alarm is on another day', (tester) async {
    await tester.pumpWidget(
        _subject([_note('other', _time.add(const Duration(days: 1)))]));
    expect(find.byKey(const Key('alarm-conflict-notice')), findsNothing);
  });

  testWidgets('hides notice for the same note', (tester) async {
    await tester.pumpWidget(_subject([_note('self', _time)], noteId: 'self'));
    expect(find.byKey(const Key('alarm-conflict-notice')), findsNothing);
  });
}
