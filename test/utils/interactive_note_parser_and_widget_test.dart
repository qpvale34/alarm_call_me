import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/interactive_note_parser.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemAssetLoader extends AssetLoader {
  const _MemAssetLoader(this._tr);
  final Map<String, dynamic> _tr;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async => _tr;
}

class _UnlockedPremium extends PremiumService {
  @override
  bool get ready => true;
  @override
  bool get unlocked => true;
}

class _FakeNoteDb extends NoteDbHelper {
  _FakeNoteDb() : super.forTesting();
  final Map<String, NoteModel> store = <String, NoteModel>{};
  final inserted = Completer<NoteModel>();

  @override
  Future<List<NoteModel>> getAll() async => store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => store[id];

  @override
  Future<NoteModel> insert(NoteModel note) async {
    store[note.id] = note;
    if (!inserted.isCompleted) inserted.complete(note);
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    store[note.id] = note;
    return 1;
  }

  @override
  Future<int> updateAlarmState(NoteModel note) async {
    store[note.id] = note;
    return 1;
  }

  @override
  Future<int> delete(String id) async {
    store.remove(id);
    return 1;
  }
}

class _TrackingAlarmCoordinator extends AlarmCoordinator {
  int scheduleCount = 0;
  int cancelCount = 0;

  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    scheduleCount++;
    return AlarmCommandResult<DateTime>(value: note.alarmTime);
  }

  @override
  Future<void> cancelNote(NoteModel note) async {
    cancelCount++;
  }
}

class _NoOpWidgetSync extends HomeWidgetSyncHelper {
  @override
  Future<void> scheduleUpdate(
    List<NoteModel> Function() notesProvider, [
    BuildContext? context,
    bool force = false,
  ]) async {}
}

late Map<String, dynamic> _trJson;

Widget _wrapWithApp(Widget child, {NoteCubit? cubit, bool dark = false}) {
  Widget wrapped = EasyLocalization(
    supportedLocales: const <Locale>[Locale('tr'), Locale('en')],
    path: 'assets/translations',
    fallbackLocale: const Locale('tr'),
    startLocale: const Locale('tr'),
    assetLoader: _MemAssetLoader(_trJson),
    saveLocale: false,
    child: NeumorphicTheme(
      theme: NeumorphicThemeData(
        baseColor: dark ? const Color(0xFF1E2A3A) : const Color(0xFFE0E5EC),
      ),
      child: Builder(
        builder: (ctx) => MaterialApp(
          localizationsDelegates: ctx.localizationDelegates,
          supportedLocales: ctx.supportedLocales,
          locale: ctx.locale,
          theme: ThemeData(
            useMaterial3: true,
            brightness: dark ? Brightness.dark : Brightness.light,
            scaffoldBackgroundColor:
                dark ? const Color(0xFF1E2A3A) : const Color(0xFFE0E5EC),
          ),
          home: child,
        ),
      ),
    ),
  );
  if (cubit != null) {
    wrapped = BlocProvider<NoteCubit>.value(value: cubit, child: wrapped);
  }
  return wrapped;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _trJson = jsonDecode(File('assets/translations/tr.json').readAsStringSync())
        as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('layout preference and top-right delivery switch',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    VoiceCustomizationService().resetForTesting();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = _FakeNoteDb();
    final note = NoteModel(
        id: 'delivery',
        alarmId: 900,
        title: 'Long reminder title for narrow cards',
        contactId: 'custom',
        contactName: 'Caller',
        alarmTime: DateTime(2030));
    db.store[note.id] = note;
    final cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: _TrackingAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync());
    addTearDown(cubit.close);
    Widget list() => _wrapWithApp(
        Scaffold(
            body: NoteListContent(
                notes: [db.store[note.id]!],
                isActiveTab: true,
                emptyMessage: '',
                emptyDescription: '')),
        cubit: cubit);
    await tester.pumpWidget(list());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('notes-layout-grid')));
    await tester.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getBool('note_list_grid'),
        true);
    final toggle = find.byKey(const ValueKey('note-delivery-delivery'));
    expect(find.byType(Switch), findsOneWidget);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(db.store[note.id]!.deliveryMode, NoteDeliveryMode.notification);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(list());
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<IconButton>(find.byKey(const ValueKey('notes-layout-grid')))
            .isSelected,
        true);
  });

  testWidgets('creation exposes pin delivery and monthly day controls',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    VoiceCustomizationService().resetForTesting();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in [
      'com.llfbandit.record/messages',
      'xyz.luan/audioplayers.global',
      'xyz.luan/audioplayers.global/events',
      'xyz.luan/audioplayers'
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async {
        if (call.method == 'create' && call.arguments is Map) {
          final id = (call.arguments as Map)['playerId'];
          messenger.setMockMethodCallHandler(
              MethodChannel('xyz.luan/audioplayers/events/$id'),
              (_) async => null);
        }
        return null;
      });
    }
    final db = _FakeNoteDb();
    final cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: _TrackingAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync());
    addTearDown(cubit.close);
    await tester.pumpWidget(_wrapWithApp(const NoteEditorView(), cubit: cubit));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Monthly caller');
    await tester.pumpAndSettle();
    final pin = find.byKey(const ValueKey('editor-note-pin'));
    await tester.ensureVisible(pin);
    await tester.tap(pin);
    final delivery = find.byKey(const ValueKey('editor-note-delivery'));
    await tester.ensureVisible(delivery);
    await tester.tap(delivery);
    await tester.pumpAndSettle();
    void expectPinnedNotification() {
      expect(
          find.descendant(
              of: pin, matching: find.byIcon(Icons.push_pin_rounded)),
          findsOneWidget);
      expect(
          find.descendant(
              of: delivery,
              matching: find.byIcon(Icons.notifications_outlined)),
          findsOneWidget);
    }

    expectPinnedNotification();
    final repeat = find.byKey(const ValueKey('note-repeat-picker'));
    await tester.ensureVisible(repeat);
    await tester.tap(repeat);
    await tester.pumpAndSettle();
    await tester.tap(find.text('note.repeatMonthly'.tr()));
    await tester.pumpAndSettle();
    final day = find.byKey(const ValueKey('note-monthly-day'));
    await tester.ensureVisible(day);
    await tester.tap(
        find.descendant(of: day, matching: find.byType(DropdownButton<int>)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('31'), 120,
        scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('31').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('31').last);
    await tester.pumpAndSettle();
    expect(tester.state<FormFieldState<int>>(day).value, 31);
    Navigator.of(tester.element(day)).pop();
    await tester.pumpAndSettle();
    expectPinnedNotification();
  });

  group('InteractiveNoteParser', () {
    test('parses checklists, bullets, headings, and paragraphs with stats', () {
      const sample = '# Haftalık Plan\n'
          '☐ Süt ve ekmek al\n'
          '☑ Raporu gönder\n'
          '- [ ] Doktora uğra\n'
          '- [x] İlaçları kontrol et\n'
          '• Önemli not maddesi\n'
          'Normal paragraf satırı';

      final blocks = InteractiveNoteParser.parseBlocks(sample);
      expect(blocks, hasLength(7));
      expect(blocks[0].type, NoteBlockType.heading);
      expect(blocks[0].headingLevel, 1);
      expect(blocks[0].text, 'Haftalık Plan');

      expect(blocks[1].type, NoteBlockType.checklist);
      expect(blocks[1].isChecked, isFalse);
      expect(blocks[1].text, 'Süt ve ekmek al');

      expect(blocks[2].type, NoteBlockType.checklist);
      expect(blocks[2].isChecked, isTrue);

      expect(blocks[3].type, NoteBlockType.checklist);
      expect(blocks[3].isChecked, isFalse);
      expect(blocks[3].text, 'Doktora uğra');

      expect(blocks[4].type, NoteBlockType.checklist);
      expect(blocks[4].isChecked, isTrue);

      expect(blocks[5].type, NoteBlockType.bullet);
      expect(blocks[5].text, 'Önemli not maddesi');

      expect(blocks[6].type, NoteBlockType.paragraph);

      final stats = InteractiveNoteParser.checklistStats(sample);
      expect(stats.total, 4);
      expect(stats.completed, 2);
      expect(stats.progress, closeTo(0.5, 0.001));
      expect(stats.isAllCompleted, isFalse);
    });

    test('toggleChecklistLine and appendChecklistItem preserve marker style',
        () {
      const unicodeDoc = '☐ İlk görev\n☑ Biten görev';
      final toggled1 = InteractiveNoteParser.toggleChecklistLine(unicodeDoc, 0);
      expect(toggled1, '☑ İlk görev\n☑ Biten görev');
      final toggled2 = InteractiveNoteParser.toggleChecklistLine(toggled1, 1);
      expect(toggled2, '☑ İlk görev\n☐ Biten görev');

      final appendedUnicode =
          InteractiveNoteParser.appendChecklistItem(unicodeDoc, 'Yeni görev');
      expect(appendedUnicode, '☐ İlk görev\n☑ Biten görev\n☐ Yeni görev');

      const mdDoc = '- [ ] Markdown görev';
      final toggledMd = InteractiveNoteParser.toggleChecklistLine(mdDoc, 0);
      expect(toggledMd, '- [x] Markdown görev');
      final appendedMd =
          InteractiveNoteParser.appendChecklistItem(mdDoc, 'İkinci');
      expect(appendedMd, '- [ ] Markdown görev\n- [ ] İkinci');
    });

    test('parseInlineTokens extracts URLs, emails, phones, hashtags cleanly',
        () {
      const text =
          'Toplantı https://meet.example.com/abc. İletişim ali@test.com veya +90 555 010 20 30 #toplantı #acil_iş (tarih 25.11.2026 sürüm 1.2.3.4)';
      final tokens = InteractiveNoteParser.parseInlineTokens(text);

      final urls =
          tokens.where((t) => t.type == NoteInlineTokenType.url).toList();
      final emails =
          tokens.where((t) => t.type == NoteInlineTokenType.email).toList();
      final phones =
          tokens.where((t) => t.type == NoteInlineTokenType.phone).toList();
      final tags =
          tokens.where((t) => t.type == NoteInlineTokenType.hashtag).toList();

      expect(urls, hasLength(1));
      expect(urls.first.text, 'https://meet.example.com/abc');
      expect(urls.first.launchValue, 'https://meet.example.com/abc');

      expect(emails, hasLength(1));
      expect(emails.first.launchValue, 'mailto:ali@test.com');

      expect(phones, hasLength(1));
      expect(phones.first.launchValue, 'tel:+905550102030');

      expect(tags.map((t) => t.text), <String>['#toplantı', '#acil_iş']);
    });

    test('applyLinePrefix, insertSnippet, and toSpokenText work accurately',
        () {
      const value = TextEditingValue(
        text: 'Birinci satır\nİkinci satır',
        selection: TextSelection.collapsed(offset: 18),
      );
      final prefixed = InteractiveNoteParser.applyLinePrefix(value, '☐ ');
      expect(prefixed.text, 'Birinci satır\n☐ İkinci satır');
      expect(prefixed.selection.baseOffset, 20);

      // Toggling same prefix removes it cleanly
      final unprefixed = InteractiveNoteParser.applyLinePrefix(prefixed, '☐ ');
      expect(unprefixed.text, 'Birinci satır\nİkinci satır');

      final withSnippet = InteractiveNoteParser.insertSnippet(
        const TextEditingValue(
          text: 'Not ',
          selection: TextSelection.collapsed(offset: 4),
        ),
        '[14:30] ',
      );
      expect(withSnippet.text, 'Not [14:30] ');
      expect(withSnippet.selection.baseOffset, 12);

      final spoken = InteractiveNoteParser.toSpokenText(
        '# Başlık\n☐ İlaç iç\n☑ Su iç\n• Doktoru ara',
      );
      expect(spoken, 'Başlık. İlaç iç. Su iç. Doktoru ara');
    });
  });

  group('InteractiveNoteContent widget', () {
    testWidgets(
      'renders turquoise style, toggles checklist, adds inline task, expands & taps hashtag',
      (tester) async {
        String currentContent =
            '☐ Market alışverişi\n☑ Faturayı öde\n#acil https://example.com\nSatır 4\nSatır 5\nSatır 6\nSatır 7';
        String? tappedTag;
        Uri? launchedUri;

        await tester.pumpWidget(
          _wrapWithApp(
            Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: StatefulBuilder(
                  builder: (context, setState) {
                    return InteractiveNoteContent(
                      content: currentContent,
                      collapsedMaxBlocks: 4,
                      onContentChanged: (updated) {
                        setState(() => currentContent = updated);
                      },
                      onHashtagTap: (tag) => tappedTag = tag,
                      urlLauncher: (uri) async {
                        launchedUri = uri;
                        return true;
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Shows checklist progress 1/2
        expect(find.text('1/2 tamamlandı'), findsOneWidget);
        // Collapsed shows expand button
        expect(find.byKey(const Key('interactive_note_expand_btn')),
            findsOneWidget);

        // Toggle first unchecked item
        await tester.tap(find.byKey(const Key('note_check_line_0')));
        await tester.pumpAndSettle();
        expect(currentContent.startsWith('☑ Market alışverişi'), isTrue);
        expect(find.text('2/2 tamamlandı'), findsOneWidget);

        // Tap hashtag chip
        await tester.tap(find.text('#acil'));
        await tester.pumpAndSettle();
        expect(tappedTag, '#acil');

        // Expand hidden blocks
        await tester.tap(find.byKey(const Key('interactive_note_expand_btn')));
        await tester.pumpAndSettle();
        expect(find.text('Satır 7'), findsOneWidget);

        final urlRichText = find.byWidgetPredicate(
          (widget) =>
              widget is RichText &&
              widget.text.toPlainText().contains('https://example.com'),
        );
        await tester.tap(urlRichText);
        await tester.pumpAndSettle();
        expect(launchedUri, Uri.parse('https://example.com'));

        // Inline quick task composer adds a new checklist item
        await tester
            .tap(find.byKey(const Key('interactive_note_add_task_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('interactive_quick_task_field')),
          'Kargoyu teslim al',
        );
        await tester
            .tap(find.byKey(const Key('interactive_quick_task_submit')));
        await tester.pumpAndSettle();

        expect(currentContent, contains('☐ Kargoyu teslim al'));
        expect(find.text('2/3 tamamlandı'), findsOneWidget);
      },
    );
  });

  group('Spacious turquoise NoteEditorView & NoteListContent integration', () {
    testWidgets(
      'NoteEditorView provides emoji insertion, selection replacement, and stats',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        VoiceCustomizationService().resetForTesting();
        final db = _FakeNoteDb();
        final cubit = NoteCubit(
          dbHelper: db,
          alarmCoordinator: _TrackingAlarmCoordinator(),
          widgetSyncHelper: _NoOpWidgetSync(),
        );
        addTearDown(cubit.close);

        await tester.pumpWidget(
          _wrapWithApp(const NoteEditorView(), cubit: cubit),
        );
        await tester.pumpAndSettle();

        final fieldFinder = find.byKey(const Key('note_editor_content_field'));
        expect(fieldFinder, findsOneWidget);
        await tester.ensureVisible(fieldFinder);
        await tester.enterText(fieldFinder, 'Sunum slaytlarını bitir');
        await tester.pumpAndSettle();

        // Open floating tools popup and tap checklist button to prepend ☐
        final toolsBtn = find.byKey(const Key('note_editor_tools_popup_btn'));
        Future<void> openTools() async {
          await tester.ensureVisible(toolsBtn);
          await tester.tap(toolsBtn);
          await tester.pumpAndSettle();
        }

        await openTools();
        await tester.tap(find.byKey(const Key('editor_toolbar_checklist')));
        await tester.pumpAndSettle();

        expect(
            find.byKey(const Key('note_editor_preview_toggle')), findsNothing);
        final controller =
            tester.widget<TextFormField>(fieldFinder).controller!;
        final original = controller.text;
        controller.selection = TextSelection.collapsed(offset: original.length);
        await openTools();
        await tester.tap(find.byKey(const Key('note_editor_emoji_btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('note_emoji_picker')), findsOneWidget);
        final emojiGrid = tester.widget<GridView>(
          find.descendant(
            of: find.byKey(const Key('note_emoji_picker')),
            matching: find.byType(GridView),
          ),
        );
        expect(emojiGrid.padding, const EdgeInsets.fromLTRB(20, 8, 20, 20));
        final pickerRect =
            tester.getRect(find.byKey(const Key('note_emoji_picker')));
        final firstTileRect =
            tester.getRect(find.byKey(const ValueKey('note_emoji_0')));
        expect(firstTileRect.left >= pickerRect.left + 16, isTrue);
        expect(firstTileRect.right <= pickerRect.right - 16, isTrue);

        await tester.tap(find.byKey(const Key('note_emoji_0')));
        await tester.pumpAndSettle();
        expect(controller.text, '$original😀');
        expect(controller.selection.baseOffset, original.length + '😀'.length);
        expect(find.byKey(const Key('note_emoji_picker')), findsNothing);

        controller.value = const TextEditingValue(
          text: 'Önce sonra',
          selection: TextSelection(baseOffset: 0, extentOffset: 4),
        );
        await openTools();
        await tester.tap(find.byKey(const Key('note_editor_emoji_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('note_emoji_1')));
        await tester.pumpAndSettle();
        expect(controller.text, '😊 sonra');
        expect(controller.selection.baseOffset, '😊'.length);

        await openTools();
        await tester.tap(find.byKey(const Key('note_editor_emoji_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('note_emoji_close')));
        await tester.pumpAndSettle();
        expect(controller.text, '😊 sonra');

        await openTools();
        await tester.tap(find.byKey(const Key('note_editor_expand_toggle')));
        await tester.pumpAndSettle();
        final field = tester.widget<TextFormField>(fieldFinder);
        expect(field.controller?.text, '😊 sonra');
      },
    );

    testWidgets(
      'toggling checklist on NoteListContent persists textContent without rescheduling alarm',
      (tester) async {
        final db = _FakeNoteDb();
        final coordinator = _TrackingAlarmCoordinator();
        final now = DateTime.now();
        final note = NoteModel(
          id: 'chk-1',
          title: 'Alışveriş',
          textContent: '☐ Ekmek\n☐ Süt',
          contactId: 'assistant',
          contactName: 'Asistan',
          alarmTime: now.add(const Duration(hours: 2)),
          alarmId: 404,
          createdAt: now,
          updatedAt: now,
        );
        db.store[note.id] = note;

        final cubit = NoteCubit(
          dbHelper: db,
          alarmCoordinator: coordinator,
          widgetSyncHelper: _NoOpWidgetSync(),
        );
        addTearDown(cubit.close);
        await cubit.loadNotes(showLoading: false);

        await tester.pumpWidget(
          _wrapWithApp(
            Scaffold(
              body: NoteListContent(
                notes: cubit.activeNotes,
                isActiveTab: true,
                emptyMessage: 'Yok',
                emptyDescription: 'Boş',
              ),
            ),
            cubit: cubit,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(InteractiveNoteContent), findsOneWidget);
        await tester.tap(find.byKey(const Key('note_check_line_0')));
        await tester.pumpAndSettle();

        expect(db.store['chk-1']?.textContent, '☑ Ekmek\n☐ Süt');
        expect(coordinator.cancelCount, 0);
        expect(coordinator.scheduleCount, 0);
      },
    );

    testWidgets(
      'per-note color picker in NoteEditorView & NoteListContent updates each note independently without rescheduling alarms, and renders bold multi-word titles',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefsService = VoiceCustomizationService()..resetForTesting();
        await prefsService.load(force: true);
        expect(
          prefsService.current.noteTextColorPalette,
          NoteTextColorPalette.turquoise,
        );

        final db = _FakeNoteDb();
        final coordinator = _TrackingAlarmCoordinator();
        final now = DateTime.now();
        final note1 = NoteModel(
          id: 'color-1',
          title: 'Haftalık Strateji ve Ürün Yol Haritası Toplantısı Hazırlığı',
          textContent: '☐ Sunum slaytları',
          contactId: 'assistant',
          contactName: 'Asistan',
          alarmTime: now.add(const Duration(hours: 2)),
          alarmId: 401,
          createdAt: now,
          updatedAt: now,
        );
        final note2 = NoteModel(
          id: 'color-2',
          title: 'Doktor Kontrolü ve Kan Tahlili Sonuçları Takibi',
          textContent: '☐ Dosyayı yanına al',
          contactId: 'doctor',
          contactName: 'Doktor',
          alarmTime: now.add(const Duration(hours: 4)),
          alarmId: 402,
          createdAt: now,
          updatedAt: now,
        );
        db.store[note1.id] = note1;
        db.store[note2.id] = note2;
        final cubit = NoteCubit(
          dbHelper: db,
          alarmCoordinator: coordinator,
          widgetSyncHelper: _NoOpWidgetSync(),
        );
        addTearDown(cubit.close);
        await cubit.loadNotes(showLoading: false);

        final premium = _UnlockedPremium();
        addTearDown(premium.dispose);

        // 1. Verify NoteListContent renders bold, multi-line titles + per-note color picker
        await tester.pumpWidget(
          _wrapWithApp(
            Scaffold(
              body: BlocBuilder<NoteCubit, NoteState>(
                builder: (context, _) => NoteListContent(
                  premiumService: premium,
                  notes: cubit.activeNotes,
                  isActiveTab: true,
                  emptyMessage: 'Yok',
                  emptyDescription: 'Boş',
                ),
              ),
            ),
            cubit: cubit,
          ),
        );
        await tester.pumpAndSettle();

        final titleWidget =
            tester.widget<Text>(find.byKey(const Key('note_title_color-1')));
        expect(titleWidget.style?.fontWeight, FontWeight.w800);
        expect((titleWidget.style?.fontSize ?? 0) >= 18.0, isTrue);
        expect((titleWidget.maxLines ?? 1) >= 2, isTrue);

        // Change note1 to rose and note2 to emerald independently
        await tester
            .ensureVisible(find.byKey(const Key('note_color_btn_color-1')));
        await tester.tap(find.byKey(const Key('note_color_btn_color-1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('note_color_color-1_rose')));
        await tester.pumpAndSettle();

        await tester
            .ensureVisible(find.byKey(const Key('note_color_btn_color-2')));
        await tester.tap(find.byKey(const Key('note_color_btn_color-2')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('note_color_color-2_emerald')));
        await tester.pumpAndSettle();

        expect(db.store['color-1']?.colorPalette, 'rose');
        expect(db.store['color-2']?.colorPalette, 'emerald');
        // Global default remains untouched and alarms were NOT rescheduled
        expect(
          prefsService.current.noteTextColorPalette,
          NoteTextColorPalette.turquoise,
        );
        expect(coordinator.cancelCount, 0);
        expect(coordinator.scheduleCount, 0);

        // 2. Verify NoteEditorView color picker also sets per-note color cleanly
        await tester.pumpWidget(
          _wrapWithApp(
              NoteEditorView(
                  existingNote: db.store['color-1'], premiumService: premium),
              cubit: cubit),
        );
        await tester.pumpAndSettle();

        final indigoChip = find.byKey(const Key('editor_content_color_indigo'));
        await tester.ensureVisible(indigoChip);
        await tester.tap(indigoChip);
        await tester.pumpAndSettle();
        expect(
            tester.widget<NeumorphicColorSwatch>(indigoChip).selected, isTrue);

        // Global default still untouched
        expect(
          prefsService.current.noteTextColorPalette,
          NoteTextColorPalette.turquoise,
        );
      },
    );
  });
}
