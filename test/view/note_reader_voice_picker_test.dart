import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/note_view/note_reader_voice_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('picker previews the current draft and clears the per-note voice',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    VoiceCustomizationService().resetForTesting();
    const channel = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'getVoices') {
        return [
          {
            'name': 'reader-local',
            'locale': 'en-GB',
            'network_required': false
          },
          {
            'name': 'turkish-local',
            'locale': 'tr-TR',
            'network_required': false
          },
        ];
      }
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    String? name, locale;
    var draft = 'First draft';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (context, setState) => NoteReaderVoicePicker(
        name: name,
        locale: locale,
        text: () => draft,
        onChanged: (n, l) => setState(() {
          name = n;
          locale = l;
        }),
      ),
    ))));
    expect(calls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('editor-reader-voice')));
    await tester.pumpAndSettle();
    expect(find.textContaining('turkish-local'), findsNothing);
    await tester.tap(find
        .descendant(of: find.byType(Dialog), matching: find.byType(ListTile))
        .last);
    await tester.pumpAndSettle();
    expect((name, locale), ('reader-local', 'en-GB'));
    draft = 'Revised reminder';
    await tester.tap(find.byKey(const ValueKey('editor-reader-preview')));
    await tester.pumpAndSettle();
    expect(calls.firstWhere((c) => c.method == 'setVoice').arguments,
        {'name': 'reader-local', 'locale': 'en-GB'});
    expect(calls.firstWhere((c) => c.method == 'speak').arguments.toString(),
        contains(draft));
    await tester.tap(find.byKey(const ValueKey('editor-reader-voice')));
    await tester.pumpAndSettle();
    await tester.tap(find
        .descendant(of: find.byType(Dialog), matching: find.byType(ListTile))
        .first);
    await tester.pumpAndSettle();
    expect((name, locale), (null, null));
  });

  testWidgets(
      'picker uses explicit Turkish language and lists only offline Turkish variants',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'pref_tts_reading_language': 'tr',
      'pref_tts_offline_system_only': true,
    });
    VoiceCustomizationService().resetForTesting();
    const channel = MethodChannel('flutter_tts');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getVoices') {
        return [
          {
            'name': 'tr-engine-alpha',
            'locale': 'tr-TR',
            'network_required': false,
          },
          {
            'name': 'tr-engine-beta',
            'locale': 'tr-CY',
            'network_required': false,
          },
          {
            'name': 'tr-engine-online',
            'locale': 'tr-TR',
            'network_required': true,
          },
          {
            'name': 'en-engine',
            'locale': 'en-US',
            'network_required': false,
          },
          {
            'name': 'other-engine',
            'locale': 'ar-SA',
            'network_required': false,
          },
        ];
      }
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: const [Locale('en'), Locale('tr')],
      home: Scaffold(
        body: NoteReaderVoicePicker(
          name: 'saved-tr-engine',
          locale: 'tr-TR',
          text: () => 'Turkish reminder',
          onChanged: (_, __) {},
        ),
      ),
    ));

    await tester.tap(find.byKey(const ValueKey('editor-reader-voice')));
    await tester.pumpAndSettle();

    expect(find.textContaining('tr-engine-alpha'), findsOneWidget);
    expect(find.textContaining('tr-engine-beta'), findsOneWidget);
    expect(find.textContaining('tr-engine-online'), findsNothing);
    expect(find.textContaining('en-engine'), findsNothing);
    expect(find.textContaining('other-engine'), findsNothing);
  });
}
