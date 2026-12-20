import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/view/call_view/active_call_screen.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AnsweredAlarm extends Fake implements NoteCubit {
  @override
  Future<void> stopAlarmForUserAction(NoteModel note, int alarmId) async {}
}

void main() {
  testWidgets('answered title-only saved note uses current reader phrases',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_tts_speak_greeting': true,
      'pref_tts_custom_greeting': 'Merhaba',
      'pref_tts_custom_farewell': 'Görüşürüz',
    });
    final spoken = <String>[];
    const channel = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getVoices') return [];
      if (call.method == 'speak') spoken.add(call.arguments as String);
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final note = NoteModel(
      id: 'old-note',
      title: 'Toplantı',
      contactId: 'manager',
      contactName: 'Kemal',
      alarmTime: DateTime(2026, 6),
      alarmId: 303,
    );
    await tester.pumpWidget(RepositoryProvider<NoteCubit>.value(
      value: _AnsweredAlarm(),
      child: MaterialApp(
          home: ActiveCallScreen(
        note: note,
        alarmSettings:
            NoteAlarmService.buildAlarmSettings(note, note.alarmTime),
      )),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(spoken, ['Merhaba', 'Toplantı', 'Görüşürüz']);
    await tester.pumpWidget(const SizedBox.shrink());

    spoken.clear();
    final textNote = note.copyWith(textContent: 'Toplantı başladı');
    await tester.pumpWidget(RepositoryProvider<NoteCubit>.value(
      value: _AnsweredAlarm(),
      child: MaterialApp(
        home: ActiveCallScreen(
          note: textNote,
          alarmSettings:
              NoteAlarmService.buildAlarmSettings(textNote, textNote.alarmTime),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    expect(spoken, [
      'Merhaba',
      'Toplantı başladı',
      'Ses kaydı var mı diye kontrol ediyorum.',
      'Ses kaydı bulunamadı.',
      'Görüşürüz'
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
