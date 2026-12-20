import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/view/call_view/active_call_screen.dart';
import 'package:clock_analog/view/note_view/note_delivery_switch.dart';
import 'package:clock_analog/view/note_view/quick_voice_note_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _StubNoteCubit extends NoteCubit {
  @override
  Future<void> stopAlarmForUserAction(NoteModel note, int alarmId) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('QuickVoiceNoteView shows call/notification delivery switch',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cubit = _StubNoteCubit();
    addTearDown(cubit.close);
    await tester.pumpWidget(
      BlocProvider<NoteCubit>.value(
        value: cubit,
        child: const MaterialApp(
          home: Scaffold(body: QuickVoiceNoteView()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final switchFinder = find.byKey(const Key('quick_voice_delivery'));
    expect(switchFinder, findsOneWidget);
    expect(tester.widget<NoteDeliverySwitch>(switchFinder).mode,
        NoteDeliveryMode.call);

    await tester.tap(
      find.descendant(of: switchFinder, matching: find.byType(Switch)),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<NoteDeliverySwitch>(switchFinder).mode,
        NoteDeliveryMode.notification);
  });

  testWidgets(
      'ending ActiveCallScreen pops only call route and preserves draft page underneath',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_call_auto_start_read': false,
    });
    const ttsChannel = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(ttsChannel, (_) async => 1);
    addTearDown(() => messenger.setMockMethodCallHandler(ttsChannel, null));

    final cubit = _StubNoteCubit();
    addTearDown(cubit.close);
    final note = NoteModel(
      id: 'incoming-1',
      title: 'Gelen Not',
      contactId: 'assistant',
      contactName: 'Asistan',
      alarmTime: DateTime(2026, 6, 1, 10, 0),
      alarmId: 404,
    );
    final controller = TextEditingController(text: 'Taslak notum');
    addTearDown(controller.dispose);
    final navKey = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      BlocProvider<NoteCubit>.value(
        value: cubit,
        child: MaterialApp(
          navigatorKey: navKey,
          home: const Scaffold(body: Text('Home')),
        ),
      ),
    );
    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'NoteEditorDraft'),
        builder: (_) => Scaffold(
          body: TextField(
            key: const Key('draft_field'),
            controller: controller,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    navKey.currentState!.push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'ActiveCallScreen'),
        builder: (_) => ActiveCallScreen(
          note: note,
          alarmSettings:
              NoteAlarmService.buildAlarmSettings(note, note.alarmTime),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byIcon(Icons.call_end));
    await tester.pumpAndSettle();

    expect(find.byType(ActiveCallScreen), findsNothing);
    expect(find.byKey(const Key('draft_field')), findsOneWidget);
    expect(controller.text, 'Taslak notum');
  });
}
