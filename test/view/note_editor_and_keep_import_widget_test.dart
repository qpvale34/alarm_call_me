import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/note_content_info_banner.dart';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/backup_share_service.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/keep_import_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/settings_view/integration_settings_panel.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryAssetLoader extends AssetLoader {
  const _MemoryAssetLoader(this._translations);

  final Map<String, dynamic> _translations;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async {
    return _translations;
  }
}

class _FakeNoteDb extends NoteDbHelper {
  _FakeNoteDb() : super.forTesting();

  final Map<String, NoteModel> store = {};

  @override
  Future<List<NoteModel>> getAll() async => store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => store[id];

  @override
  Future<NoteModel> insert(NoteModel note) async {
    store[note.id] = note;
    return note;
  }

  @override
  Future<int> update(NoteModel note) async {
    store[note.id] = note;
    return 1;
  }
}

class _FakeAlarmCoordinator extends AlarmCoordinator {
  @override
  Future<AlarmCommandResult<DateTime>> scheduleTrackedNote(
    NoteModel note, {
    DateTime? now,
    bool replaceExisting = true,
  }) async {
    return const AlarmCommandResult<DateTime>(value: null);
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

class _NoOpBackupShareService extends BackupShareService {
  @override
  Future<void> cleanupExpiredExports() async {}
}

Map<String, dynamic> _trTranslations = <String, dynamic>{};

Widget _wrapWithApp(Widget child, {required NoteCubit cubit}) {
  const surface = Color(0xFFE0E5EC);
  return EasyLocalization(
    supportedLocales: const [Locale('tr'), Locale('en')],
    path: 'assets/translations',
    fallbackLocale: const Locale('tr'),
    startLocale: const Locale('tr'),
    assetLoader: _MemoryAssetLoader(_trTranslations),
    saveLocale: false,
    child: BlocProvider<NoteCubit>.value(
      value: cubit,
      child: NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: surface),
        child: Builder(
          builder: (context) => MaterialApp(
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            theme: ThemeData(
              useMaterial3: true,
              scaffoldBackgroundColor: surface,
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.pink),
            ),
            home: Scaffold(body: child),
          ),
        ),
      ),
    ),
  );
}

Uint8List _makeKeepZip(List<Map<String, dynamic>> notes) {
  final archive = Archive();
  for (var i = 0; i < notes.length; i++) {
    final bytes = utf8.encode(jsonEncode(notes[i]));
    archive.addFile(
      ArchiveFile('Takeout/Keep/note_$i.json', bytes.length, bytes),
    );
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

const _testOwnerCode = 'owner-code-test-fixture';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _trTranslations =
        jsonDecode(File('assets/translations/tr.json').readAsStringSync())
            as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
    await initializeDateFormatting('tr');
    await initializeDateFormatting('en');
  });

  Future<void> openLongNote(WidgetTester tester, {double width = 360}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final cubit = NoteCubit(
        dbHelper: _FakeNoteDb(),
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync());
    addTearDown(cubit.close);
    final note = NoteModel(
      id: 'long-note',
      title: 'Test',
      contactId: 'assistant',
      contactName: 'Test',
      textContent: List.generate(60, (i) => 'Line $i').join('\n'),
      alarmTime: DateTime(2099, 6, 3, 13, 40),
      alarmId: 7,
    );
    await tester.pumpWidget(
        _wrapWithApp(NoteEditorView(existingNote: note), cubit: cubit));
    await tester.pumpAndSettle();
  }

  testWidgets('editor tools fit two rows on phones and one on wide screens',
      (tester) async {
    await openLongNote(tester, width: 320);
    expect(find.byKey(const Key('note_editor_info_toggle')), findsNothing);
    expect(find.byType(NoteContentInfoBanner), findsNothing);
    final tools = find.descendant(
        of: find.byKey(const Key('editor-tool-layout')),
        matching: find.byType(NeumorphicToolButton));
    for (final width in [320.0, 390.0, 800.0]) {
      tester.view.physicalSize = Size(width, 640);
      await tester.pumpAndSettle();
      expect(tools, findsNWidgets(11));
      final rows = <int, int>{};
      for (var i = 0; i < 11; i++) {
        final rect = tester.getRect(tools.at(i));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
        expect(rect.width, greaterThanOrEqualTo(40));
        rows.update(rect.center.dy.round(), (count) => count + 1,
            ifAbsent: () => 1);
      }
      expect(rows.values, width < 800 ? [5, 6] : [11]);
      expect(tester.takeException(), isNull);
    }

    final saveButtonFinder = find.byKey(const Key('note_editor_save_button'));
    await tester.ensureVisible(saveButtonFinder);
    await tester.pumpAndSettle();
    expect(saveButtonFinder.hitTestable(), findsOneWidget);
    expect(
        tester.widget<NeumorphicButton>(saveButtonFinder).onPressed, isNotNull);
  });

  for (final down in [true, false]) {
    testWidgets(
        'one drag moves the text then the page at the ${down ? "end" : "start"}',
        (tester) async {
      await openLongNote(tester);
      final field = find.byKey(const Key('note_editor_content_field'));
      final page = tester
          .widget<SingleChildScrollView>(
              find.byKey(const Key('note-editor-page')))
          .controller!
          .position;
      final inner = tester
          .state<ScrollableState>(
              find.descendant(of: field, matching: find.byType(Scrollable)))
          .position;
      expect(inner.maxScrollExtent, greaterThan(100));
      expect(page.maxScrollExtent, greaterThan(200));
      page.jumpTo(page.maxScrollExtent / 2);
      final edge = down ? inner.maxScrollExtent : inner.minScrollExtent;
      final direction = down ? 1.0 : -1.0;
      inner.jumpTo(edge - direction * 75);
      await tester.pumpAndSettle();
      final pageStart = page.pixels;
      final gesture = await tester.startGesture(tester.getCenter(field));
      await gesture.moveBy(Offset(0, -direction * 40));
      await tester.pump();
      expect(page.pixels, pageStart);
      await gesture.moveBy(Offset(0, -direction * 85));
      await tester.pump();
      expect(inner.pixels, closeTo(edge, 0.1));
      final afterBoundary = page.pixels;
      expect((afterBoundary - pageStart) * direction, greaterThan(0));
      await gesture.moveBy(Offset(0, -direction * 35));
      await tester.pump();
      expect((page.pixels - afterBoundary) * direction, closeTo(35, 1));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  void expectOceanLinkField(WidgetTester tester) {
    const palette = NoteTextColorPalette.ocean;
    final surface = find.byKey(const Key('editor_link_surface'));
    final field = tester.widget<TextField>(
      find.descendant(of: surface, matching: find.byType(TextField)),
    );
    expect(tester.widget<Neumorphic>(surface).style!.color, palette.lightBg);
    expect(field.style!.color, palette.lightText);
    expect(field.cursorColor, palette.lightAccent);
    expect(field.decoration!.hintStyle!.color, palette.lightText);
  }

  testWidgets(
      'editing a note shows the ocean field and retains the attached URL',
      (tester) async {
    await openLongNote(tester);
    final link = find.byKey(const Key('editor-add-link'));
    final input = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.url);
    expect(input, findsNothing);
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expectOceanLinkField(tester);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);
    await tester.tap(input);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(input, 'https://example.com/page');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    final savedLink = find.text('https://example.com/page');
    expect(savedLink, findsOneWidget);
    expect(tester.widget<Text>(savedLink).style!.color,
        NoteTextColorPalette.ocean.lightText);
    expect(tester.widget<NeumorphicToolButton>(link).count, 1);
  });

  testWidgets('New note does not focus content on the opening frame',
      (tester) async {
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(_wrapWithApp(const NoteEditorView(), cubit: cubit));
    await tester.pump();
    final content = find.byKey(const Key('note_editor_content_field'));
    final editable = tester.widget<EditableText>(
      find.descendant(of: content, matching: find.byType(EditableText)),
    );
    expect(editable.focusNode.hasFocus, isFalse);
  });

  testWidgets('content tap then image action and system back closes keyboard',
      (tester) async {
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(_wrapWithApp(const NoteEditorView(), cubit: cubit));
    await tester.pumpAndSettle();
    final content = find.byKey(const Key('note_editor_content_field'));
    await Scrollable.ensureVisible(tester.element(content), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(content);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    final image = find.byKey(const Key('editor-add-image'));
    await tester.ensureVisible(image);
    await tester.pumpAndSettle();
    await tester.tap(image);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('existing note does not focus content on open', (tester) async {
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    final note = NoteModel(
      id: 'edit-focus-test',
      title: 'Test',
      contactId: 'assistant',
      contactName: 'Test',
      textContent: 'Existing note',
      alarmTime: DateTime(2099),
      alarmId: 7,
    );
    await tester.pumpWidget(
        _wrapWithApp(NoteEditorView(existingNote: note), cubit: cubit));
    await tester.pumpAndSettle();
    final content = find.byKey(const Key('note_editor_content_field'));
    final editable = tester.widget<EditableText>(
      find.descendant(of: content, matching: find.byType(EditableText)),
    );
    expect(editable.focusNode.hasFocus, isFalse);
  });

  testWidgets(
      'editor hides time presets and content heading, places colors below canvas, and uses compact header',
      (tester) async {
    final cubit = NoteCubit(
        dbHelper: _FakeNoteDb(),
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync());
    addTearDown(cubit.close);
    final existing = NoteModel(
        id: 'preset-test',
        title: 'Test',
        contactId: 'assistant',
        contactName: 'Test',
        alarmTime: DateTime(2099, 6, 3, 13, 40),
        alarmId: 1);
    await tester.pumpWidget(
        _wrapWithApp(NoteEditorView(existingNote: existing), cubit: cubit));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('note_editor_morning_preset')), findsNothing);
    expect(find.byKey(const Key('note_editor_evening_preset')), findsNothing);
    expect(find.text('note.content'), findsNothing);
    expect(tester.widget<AppBar>(find.byType(AppBar)).toolbarHeight, 40);

    final contentField = find.byKey(const Key('note_editor_content_field'));
    final statsRow = find.byKey(const Key('note_editor_stats_row'));
    final colorDefault = find.byKey(const Key('editor_content_color_default'));
    final dictateBtn = find.byKey(const Key('note_editor_dictate_btn'));
    final toolsPopupBtn = find.byKey(const Key('note_editor_tools_popup_btn'));
    expect(
      tester.getTopLeft(colorDefault).dy,
      greaterThan(tester.getBottomLeft(contentField).dy),
    );
    expect(statsRow, findsOneWidget);
    expect(dictateBtn, findsOneWidget);
    expect(toolsPopupBtn, findsOneWidget);
    expect(
      find.descendant(of: statsRow, matching: dictateBtn),
      findsOneWidget,
    );
    expect(
      find.descendant(of: statsRow, matching: toolsPopupBtn),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(statsRow).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(contentField).dy),
    );
    expect(
      tester.getTopLeft(colorDefault).dy,
      greaterThan(tester.getBottomLeft(statsRow).dy),
    );
    final dictateIcon = tester.widget<Icon>(
      find.descendant(of: dictateBtn, matching: find.byType(Icon)),
    );
    expect(dictateIcon.icon, Icons.mic_rounded);
    expect(dictateIcon.color, NoteTextColorPalette.rose.lightAccent);
  });

  testWidgets(
      'NoteEditorView dictate button inserts speech text at cursor and handles errors',
      (tester) async {
    const channel = MethodChannel('com.notecaller.app/widget');
    String? receivedLocale;
    var shouldFail = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'dictate') {
        receivedLocale = call.arguments as String?;
        if (shouldFail) throw PlatformException(code: 'unavailable');
        return 'yeni metin';
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(
      _wrapWithApp(const NoteEditorView(), cubit: cubit),
    );
    await tester.pumpAndSettle();

    final fieldFinder = find.byKey(const Key('note_editor_content_field'));
    final dictateBtn = find.byKey(const Key('note_editor_dictate_btn'));
    await tester.enterText(fieldFinder, 'Merhaba');
    await tester.pumpAndSettle();

    final controller = tester.widget<TextFormField>(fieldFinder).controller!;
    controller.selection =
        TextSelection.collapsed(offset: controller.text.length);

    await tester.ensureVisible(dictateBtn);
    await tester.tap(dictateBtn);
    await tester.pumpAndSettle();

    expect(receivedLocale, 'tr');
    expect(controller.text, 'Merhaba yeni metin');
    expect(find.text('3 kelime • 18 karakter'), findsOneWidget);

    shouldFail = true;
    await tester.tap(dictateBtn);
    await tester.pumpAndSettle();
    expect(find.text('Sesle yazma kullanılamıyor.'), findsOneWidget);
  });

  testWidgets(
      'NoteEditorView save button is in form with check icon and Notu Kaydet text',
      (
    tester,
  ) async {
    final db = _FakeNoteDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);

    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('tr'), Locale('en')],
        path: 'assets/translations',
        fallbackLocale: const Locale('tr'),
        startLocale: const Locale('tr'),
        assetLoader: _MemoryAssetLoader(_trTranslations),
        saveLocale: false,
        child: BlocProvider<NoteCubit>.value(
          value: cubit,
          child: NeumorphicTheme(
            theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
            child: Builder(
              builder: (context) => MaterialApp(
                localizationsDelegates: context.localizationDelegates,
                supportedLocales: context.supportedLocales,
                locale: context.locale,
                home: const NoteEditorView(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NoteContentInfoBanner), findsNothing);
    expect(find.byKey(const Key('note_editor_info_toggle')), findsNothing);

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.floatingActionButton, isNull);

    final pageFinder = find.byKey(const Key('note-editor-page'));
    final saveButtonFinder = find.descendant(
      of: pageFinder,
      matching: find.byKey(const Key('note_editor_save_button')),
    );
    await tester.ensureVisible(saveButtonFinder);
    await tester.pumpAndSettle();

    expect(saveButtonFinder.hitTestable(), findsOneWidget);
    final saveButton = tester.widget<NeumorphicButton>(saveButtonFinder);
    expect(saveButton.onPressed, isNotNull);
    expect(saveButton.style?.color, scaffold.backgroundColor);
    expect(
      find.descendant(
        of: saveButtonFinder,
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: saveButtonFinder,
        matching: find.text('Notu Kaydet'),
      ),
      findsOneWidget,
    );

    final saveRect = tester.getRect(saveButtonFinder);
    expect(saveRect.left, closeTo(20, 1));
    expect(saveRect.right, closeTo(380, 1));
    expect(saveRect.height, greaterThanOrEqualTo(48));
    expect(
        saveRect.top,
        greaterThan(tester
            .getBottomLeft(find.byKey(const Key('editor-schedule-summary')))
            .dy));

    final toolsBtn = find.byKey(const Key('note_editor_tools_popup_btn'));
    await tester.ensureVisible(toolsBtn);
    await tester.tap(toolsBtn);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('note_editor_tools_dialog')), findsOneWidget);
    for (final key in [
      'note_editor_emoji_btn',
      'note_editor_expand_toggle',
      'editor_toolbar_bullet',
      'editor_toolbar_checklist',
      'editor_toolbar_heading',
      'editor_toolbar_tag',
      'editor_toolbar_time',
    ]) {
      expect(find.byKey(Key(key)), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('note_editor_tools_close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('note_editor_tools_dialog')), findsNothing);
  });

  testWidgets('new note colors are free and keep the URL field ocean blue',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final premium = PremiumService(
      ownerCode: _testOwnerCode,
      publishEntitlement: (_) async {},
    );
    await premium.initialize();
    addTearDown(premium.dispose);
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
        _wrapWithApp(NoteEditorView(premiumService: premium), cubit: cubit));
    await tester.pumpAndSettle();
    final titleColor = find.byKey(const Key('editor_title_color_amber'));
    await tester.ensureVisible(titleColor);
    await tester.tap(titleColor);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('support_dialog')), findsNothing);
    expect(tester.widget<NeumorphicColorSwatch>(titleColor).selected, isTrue);
    final contentColor = find.byKey(const Key('editor_content_color_amber'));
    await tester.ensureVisible(contentColor);
    await tester.tap(contentColor);
    await tester.pumpAndSettle();
    expect(premium.unlocked, isFalse);
    expect(find.byKey(const Key('premium-reward-dialog')), findsNothing);
    expect(tester.widget<NeumorphicColorSwatch>(contentColor).selected, isTrue);
    final link = find.byKey(const Key('editor-add-link'));
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expectOceanLinkField(tester);
  });

  testWidgets('custom photo selection is free', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final premium = PremiumService(
      ownerCode: _testOwnerCode,
      publishEntitlement: (_) async {},
    );
    await premium.initialize();
    addTearDown(premium.dispose);
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(
        _wrapWithApp(NoteEditorView(premiumService: premium), cubit: cubit));
    await tester.pumpAndSettle();
    final custom = find.byKey(const Key('editor-custom-caller'));
    await tester.ensureVisible(custom);
    await tester.tap(custom);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.byKey(const Key('premium-reward-dialog')), findsNothing);
  });

  testWidgets('NoteEditorView offers camera and gallery for image and video',
      (tester) async {
    final db = _FakeNoteDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(_wrapWithApp(const NoteEditorView(), cubit: cubit));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('editor-add-image')), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('editor-add-image')));
    await tester.pumpAndSettle();
    expect(find.text('Resim Çek'), findsOneWidget);
    expect(find.text('Galeriden Seç'), findsOneWidget);
    await tester.tap(find.text('Galeriden Seç'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.byKey(const ValueKey('editor-add-video')), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('editor-add-video')));
    await tester.pumpAndSettle();
    expect(find.text('Video Çek'), findsOneWidget);
    expect(find.text('Galeriden Seç'), findsOneWidget);
  });

  testWidgets('Note editor groups voice and ringtone sources in sheets',
      (tester) async {
    final cubit = NoteCubit(
      dbHelper: _FakeNoteDb(),
      alarmCoordinator: _FakeAlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await tester.pumpWidget(_wrapWithApp(const NoteEditorView(), cubit: cubit));
    await tester.pumpAndSettle();

    final callerImage = find.byIcon(Icons.add_photo_alternate);
    expect(tester.widget<Icon>(callerImage).color, Colors.pinkAccent);

    final voice = find.byKey(const ValueKey('editor-add-voice'));
    await tester.scrollUntilVisible(voice, 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Ses kaydet'), findsNothing);
    await tester.tap(voice);
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: sheet, matching: find.text('Ses kaydet')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Dosyadan ses seç')),
      findsOneWidget,
    );
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();

    final ringtone = find.byKey(const ValueKey('editor-ringtone'));
    await tester.scrollUntilVisible(ringtone, 300,
        scrollable: find.byType(Scrollable).first);
    expect(
      find.descendant(
          of: ringtone, matching: find.byTooltip(RegExp('Varsayılan'))),
      findsOneWidget,
    );
    await tester.tap(ringtone);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet, matching: find.text('Varsayılan')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.text('Dosyadan Seç'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('Zil sesini dinle')),
      findsOneWidget,
    );
  });

  testWidgets(
    'IntegrationSettingsPanel opens Takeout URL and imports all Keep notes including archived by default',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = _FakeNoteDb();
      final tempDir = Directory.systemTemp.createTempSync('keep_widget_test_');
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);

      final launchedUris = <Uri>[];
      final keepZip = _makeKeepZip([
        {
          'title': 'Takeout Test Notu',
          'textContent': 'ZIP icinden geldi',
          'isArchived': false,
          'isTrashed': false,
          'createdTimestampUsec': 1700100000000000,
          'userEditedTimestampUsec': 1700100000000000,
        },
        {
          'title': 'Arsiv Notu',
          'textContent': 'Arsivlenmis',
          'isArchived': true,
          'isTrashed': false,
          'createdTimestampUsec': 1700101000000000,
          'userEditedTimestampUsec': 1700101000000000,
        },
      ]);

      await tester.pumpWidget(
        _wrapWithApp(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: IntegrationSettingsPanel(
              shareService: _NoOpBackupShareService(),
              keepImportService: KeepImportService(
                database: db,
                mediaDirectoryProvider: () async => tempDir,
              ),
              takeoutLauncher: (uri) async {
                launchedUris.add(uri);
                return true;
              },
              keepFilePicker: () async => [
                KeepImportInputFile(name: 'takeout-keep.zip', bytes: keepZip),
              ],
            ),
          ),
          cubit: cubit,
        ),
      );
      await tester.pumpAndSettle();

      for (final surface
          in tester.widgetList<Neumorphic>(find.byType(Neumorphic))) {
        final color = surface.style?.color;
        if (color != null) expect(color.a, 1);
      }
      for (final button in tester
          .widgetList<NeumorphicButton>(find.byType(NeumorphicButton))) {
        final color = button.style?.color;
        if (color != null) expect(color.a, 1);
      }

      // 1. Direct Takeout shortcut button opens Keep-only Takeout page
      await tester.ensureVisible(
        find.byKey(const Key('keep_open_takeout_btn')),
      );
      await tester.tap(find.byKey(const Key('keep_open_takeout_btn')));
      await tester.pumpAndSettle();
      expect(launchedUris, [KeepImportService.takeoutKeepUri]);

      // 2. Open guide sheet and pick ZIP directly -> both regular & archived imported
      await tester.ensureVisible(
        find.byKey(const Key('keep_import_guide_btn')),
      );
      await tester.tap(find.byKey(const Key('keep_import_guide_btn')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('keep_sheet_open_takeout_btn')),
        findsOneWidget,
      );
      final switchWidget = tester.widget<SwitchListTile>(
        find.byKey(const Key('keep_include_archived_switch')),
      );
      expect(switchWidget.value, isTrue);

      await tester.tap(find.byKey(const Key('keep_sheet_pick_file_btn')));
      await tester.pumpAndSettle();

      expect(db.store.length, 2);
      expect(db.store['keep_1700100000000000']?.title, 'Takeout Test Notu');
      expect(db.store['keep_1700101000000000']?.title, 'Arsiv Notu');
      expect(cubit.notes.length, 2);
    },
  );

  testWidgets(
    'IntegrationSettingsPanel respects optional archived-notes toggle when switched off',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = _FakeNoteDb();
      final tempDir = Directory.systemTemp.createTempSync(
        'keep_widget_toggle_test_',
      );
      addTearDown(() {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      });

      final cubit = NoteCubit(
        dbHelper: db,
        alarmCoordinator: _FakeAlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync(),
      );
      addTearDown(cubit.close);

      final keepZip = _makeKeepZip([
        {
          'title': 'Aktif Not',
          'textContent': 'Normal',
          'isArchived': false,
          'isTrashed': false,
          'createdTimestampUsec': 1700200000000000,
          'userEditedTimestampUsec': 1700200000000000,
        },
        {
          'title': 'Gizli Arsiv',
          'textContent': 'Atlanacak',
          'isArchived': true,
          'isTrashed': false,
          'createdTimestampUsec': 1700201000000000,
          'userEditedTimestampUsec': 1700201000000000,
        },
      ]);

      await tester.pumpWidget(
        _wrapWithApp(
          SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: IntegrationSettingsPanel(
              shareService: _NoOpBackupShareService(),
              keepImportService: KeepImportService(
                database: db,
                mediaDirectoryProvider: () async => tempDir,
              ),
              keepFilePicker: () async => [
                KeepImportInputFile(name: 'takeout-keep.zip', bytes: keepZip),
              ],
            ),
          ),
          cubit: cubit,
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const Key('keep_import_guide_btn')),
      );
      await tester.tap(find.byKey(const Key('keep_import_guide_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('keep_include_archived_switch')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('keep_sheet_pick_file_btn')));
      await tester.pumpAndSettle();

      expect(db.store.length, 1);
      expect(db.store['keep_1700200000000000']?.title, 'Aktif Not');
      expect(db.store.containsKey('keep_1700201000000000'), isFalse);
    },
  );
}
