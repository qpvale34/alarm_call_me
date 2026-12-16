import 'package:clock_analog/services/premium_service.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/note_share_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/view/common_widget/note_content_info_banner.dart';
import 'package:clock_analog/view/common_widget/slogan_widget.dart';
import 'package:clock_analog/view/note_view/active_notes_view.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemAssetLoader extends AssetLoader {
  const _MemAssetLoader();

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      locale.languageCode == 'en' ? _enJson : _trJson;
}

class _TestPremium extends PremiumService {
  _TestPremium(this.allowed);
  bool allowed;
  @override
  bool get ready => true;
  @override
  bool get unlocked => allowed;
  @override
  Future<void> loadProduct() async {}
}

class _FakeDb extends NoteDbHelper {
  _FakeDb() : super.forTesting();
  final Map<String, NoteModel> store = <String, NoteModel>{};

  @override
  Future<List<NoteModel>> getAll() async => store.values.toList();

  @override
  Future<NoteModel?> getById(String id) async => store[id];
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
late Map<String, dynamic> _enJson;

Widget _wrapWithApp(
  Widget child, {
  required NoteCubit cubit,
  Locale locale = const Locale('tr'),
}) {
  return EasyLocalization(
    supportedLocales: const <Locale>[Locale('tr'), Locale('en')],
    path: 'assets/translations',
    fallbackLocale: const Locale('tr'),
    startLocale: locale,
    assetLoader: const _MemAssetLoader(),
    saveLocale: false,
    child: BlocProvider<NoteCubit>.value(
      value: cubit,
      child: NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
        child: Builder(
          builder: (ctx) => MaterialApp(
            localizationsDelegates: ctx.localizationDelegates,
            supportedLocales: ctx.supportedLocales,
            locale: ctx.locale,
            theme: ThemeData(
              useMaterial3: true,
              scaffoldBackgroundColor: const Color(0xFFE0E5EC),
            ),
            home: Scaffold(body: child),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues(<String, Object>{});
    _trJson = jsonDecode(File('assets/translations/tr.json').readAsStringSync())
        as Map<String, dynamic>;
    _enJson = jsonDecode(File('assets/translations/en.json').readAsStringSync())
        as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
    await initializeDateFormatting('tr');
  });

  testWidgets('Active header and expanded info are English and hide cleanly',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    VoiceCustomizationService().resetForTesting();
    final db = _FakeDb();
    final now = DateTime.now();
    db.store['english-note'] = NoteModel(
      id: 'english-note',
      title: 'Meeting',
      textContent: 'Prepare slides',
      contactId: 'manager',
      contactName: 'Manager',
      alarmTime: now.add(const Duration(hours: 2)),
      alarmId: 102,
      createdAt: now,
      updatedAt: now,
    );
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await cubit.loadNotes(showLoading: false);
    await tester.pumpWidget(_wrapWithApp(
      const ActiveNotesView(),
      cubit: cubit,
      locale: const Locale('en'),
    ));
    await tester.pumpAndSettle();

    expect(find.text('1 active'), findsOneWidget);
    expect(find.byTooltip('Show / hide info banner'), findsOneWidget);
    expect(find.text('Notes Assistant'), findsOneWidget);
    expect(find.text('What you can add to your notes:'), findsNothing);
    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();
    expect(find.text('What you can add to your notes:'), findsOneWidget);
    expect(
        find.text(
            'Let Notes Assistant call you and read your saved notes aloud as a reminder.'),
        findsOneWidget);
    for (final label in [
      'Text',
      'Photo',
      'Video',
      'Voice',
      'Audio file',
      'Link & YouTube',
      'Ringtone'
    ]) {
      expect(find.text(label), findsOneWidget,
          reason: 'expanded panel label: $label');
    }
    final activeContext = tester.element(find.byType(ActiveNotesView));
    await activeContext.setLocale(const Locale('tr'));
    await tester.pumpAndSettle();
    expect(find.text('Notlarına ekleyebileceklerin:'), findsOneWidget);
    expect(find.text('1 aktif'), findsOneWidget);
    expect(find.text('What you can add to your notes:'), findsNothing);
    await activeContext.setLocale(const Locale('en'));
    await tester.pumpAndSettle();
    expect(find.text('What you can add to your notes:'), findsOneWidget);
    expect(find.text('1 active'), findsOneWidget);
    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();
    expect(find.text('What you can add to your notes:'), findsNothing);
    expect(
        find.text(
            'Let Notes Assistant call you and read your saved notes aloud as a reminder.'),
        findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('NoteShareService', () {
    test('formats text with schedule, repeat, body, links and shares media',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('note_share_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final imgFile = File(p.join(tempDir.path, 'photo.jpg'))
        ..writeAsBytesSync(<int>[1, 2, 3]);
      final voiceFile = File(p.join(tempDir.path, 'voice.m4a'))
        ..writeAsBytesSync(<int>[4, 5, 6]);

      final note = NoteModel(
        id: 'share-1',
        title: 'Doktor Randevusu',
        textContent: 'Tahlil sonuçlarını götür.',
        contactId: 'doctor',
        contactName: 'Dr. Ayşe',
        alarmTime: DateTime(2026, 12, 1, 9, 30),
        alarmId: 777,
        repeatDays: const <int>[RepeatUtils.dailySentinel],
        imagePaths: <String>[imgFile.path, '/nonexistent/missing.jpg'],
        voiceNotePath: voiceFile.path,
        links: const <String>['https://hastane.example.com'],
        createdAt: DateTime(2026, 11, 25),
        updatedAt: DateTime(2026, 11, 25),
      );

      final captured = <ShareParams>[];
      final service = NoteShareService(
        shareInvoker: (params) async {
          captured.add(params);
          return ShareResult.unavailable;
        },
      );

      // With media -> attaches existing 2 files with accurate MIME types
      await service.shareNote(note, includeMedia: true, localeTag: 'tr');
      expect(captured, hasLength(1));
      expect(captured.first.text, contains('Doktor Randevusu'));
      expect(captured.first.text, contains('Dr. Ayşe'));
      expect(captured.first.text, contains('Tahlil sonuçlarını götür.'));
      expect(captured.first.text, contains('https://hastane.example.com'));
      expect(captured.first.files, hasLength(2));
      expect(captured.first.files![0].mimeType, 'image/jpeg');
      expect(captured.first.files![1].mimeType, 'audio/mp4');

      // Text-only -> sends formatted text with no files
      await service.shareNote(note, includeMedia: false, localeTag: 'tr');
      expect(captured, hasLength(2));
      expect(captured.last.files, isNull);
      expect(captured.last.text, contains('Doktor Randevusu'));
    });
  });

  testWidgets(
      'ActiveNotesView collapses top banners when notes exist and toggles cleanly on info tap',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    VoiceCustomizationService().resetForTesting();

    final db = _FakeDb();
    final now = DateTime.now();
    db.store['n1'] = NoteModel(
      id: 'n1',
      title: 'Toplantı',
      textContent: 'Sunum hazırla',
      contactId: 'manager',
      contactName: 'Müdür',
      alarmTime: now.add(const Duration(hours: 2)),
      alarmId: 101,
      createdAt: now,
      updatedAt: now,
    );

    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await cubit.loadNotes(showLoading: false);

    await tester.pumpWidget(
      _wrapWithApp(const ActiveNotesView(), cubit: cubit),
    );
    await tester.pumpAndSettle();

    // Compact header is visible; bulky top banners are hidden by default
    expect(
        find.byKey(const Key('active_notes_info_toggle_btn')), findsOneWidget);
    expect(find.byType(SloganWidget), findsNothing);
    expect(find.byType(NoteContentInfoBanner), findsNothing);

    // Tapping info button expands SloganWidget + NoteContentInfoBanner
    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(SloganWidget), findsOneWidget);
    expect(find.byType(NoteContentInfoBanner), findsOneWidget);

    // Tapping info button again collapses them back
    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(SloganWidget), findsNothing);
    expect(find.byType(NoteContentInfoBanner), findsNothing);
  });

  testWidgets(
      'ActiveNotesView shows onboarding info banner automatically when active list is empty',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    VoiceCustomizationService().resetForTesting();

    final db = _FakeDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await cubit.loadNotes(showLoading: false);

    await tester.pumpWidget(
      _wrapWithApp(const ActiveNotesView(), cubit: cubit),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NoteContentInfoBanner), findsOneWidget);

    // Tapping info toggle hides empty onboarding banner, tapping again restores it
    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(NoteContentInfoBanner), findsNothing);

    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();
    expect(find.byType(NoteContentInfoBanner), findsOneWidget);
  });

  testWidgets(
      'ActiveNotesView keeps toggle button when showHomeInfoBanner is true and persists hide on tap',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final customization = VoiceCustomizationService();
    customization.resetForTesting();
    await customization.update(
      customization.current.copyWith(showHomeInfoBanner: true),
    );

    final db = _FakeDb();
    final now = DateTime.now();
    db.store['n1'] = NoteModel(
      id: 'n1',
      title: 'Toplantı',
      textContent: 'Sunum hazırla',
      contactId: 'manager',
      contactName: 'Müdür',
      alarmTime: now.add(const Duration(hours: 2)),
      alarmId: 101,
      createdAt: now,
      updatedAt: now,
    );

    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await cubit.loadNotes(showLoading: false);

    await tester.pumpWidget(
      _wrapWithApp(const ActiveNotesView(), cubit: cubit),
    );
    await tester.pumpAndSettle();

    expect(
        find.byKey(const Key('active_notes_info_toggle_btn')), findsOneWidget);
    expect(find.byType(SloganWidget), findsOneWidget);
    expect(find.byType(NoteContentInfoBanner), findsOneWidget);

    await tester.tap(find.byKey(const Key('active_notes_info_toggle_btn')));
    await tester.pumpAndSettle();

    expect(find.byType(SloganWidget), findsNothing);
    expect(find.byType(NoteContentInfoBanner), findsNothing);
    expect(customization.current.showHomeInfoBanner, isFalse);
  });

  testWidgets(
      'ActiveNotesView renders CircularProgressIndicator while NoteCubit is in NoteInitial before loadNotes',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    VoiceCustomizationService().resetForTesting();

    final db = _FakeDb();
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(
      _wrapWithApp(const ActiveNotesView(), cubit: cubit),
    );
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(NoteContentInfoBanner), findsNothing);
  });

  testWidgets(
      'NoteListContent share button shares text and links directly without media or prompt sheet',
      (tester) async {
    final tempDir = Directory.systemTemp.createTempSync('share_widget_test_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final imgFile = File(p.join(tempDir.path, 'pic.png'))
      ..writeAsBytesSync(<int>[9, 8, 7]);

    final now = DateTime.now();
    final textOnlyNote = NoteModel(
      id: 'txt-1',
      title: 'Sadece Metin Notu',
      textContent: 'Markete uğra',
      contactId: 'assistant',
      contactName: 'Asistan',
      alarmTime: now.add(const Duration(hours: 1)),
      alarmId: 201,
      createdAt: now,
      updatedAt: now,
    );
    final mediaNote = NoteModel(
      id: 'med-1',
      title: 'Fotoğraflı Not',
      textContent: 'Fiş fotoğrafı ekli',
      contactId: 'assistant',
      contactName: 'Asistan',
      alarmTime: now.add(const Duration(hours: 2)),
      alarmId: 202,
      imagePaths: <String>[imgFile.path],
      links: const <String>['https://ornek.com/fis'],
      createdAt: now,
      updatedAt: now,
    );

    final captured = <ShareParams>[];
    final fakeShareService = NoteShareService(
      shareInvoker: (params) async {
        captured.add(params);
        return ShareResult.unavailable;
      },
    );

    final cubit = NoteCubit(
      dbHelper: _FakeDb(),
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);

    await tester.pumpWidget(
      _wrapWithApp(
        NoteListContent(
          notes: <NoteModel>[textOnlyNote, mediaNote],
          isActiveTab: true,
          emptyMessage: 'Boş',
          emptyDescription: 'Açıklama',
          shareService: fakeShareService,
          premiumService: _TestPremium(true),
        ),
        cubit: cubit,
      ),
    );
    await tester.pumpAndSettle();

    // 1. Text-only note shares immediately without extra sheet
    await tester.tap(find.byKey(const Key('share_note_btn_txt-1')));
    await tester.pumpAndSettle();
    expect(captured, hasLength(1));
    expect(captured.first.text, contains('Markete uğra'));
    expect(captured.first.files, isNull);

    // 2. Media+link note shares directly (text + links only, no media files or prompt sheet)
    await tester.ensureVisible(find.byKey(const Key('share_note_btn_med-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('share_note_btn_med-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('share_with_media_option')), findsNothing);
    expect(find.byKey(const Key('share_text_only_option')), findsNothing);
    expect(captured, hasLength(2));
    expect(captured.last.files, isNull);
    expect(captured.last.text, contains('Fiş fotoğrafı ekli'));
    expect(captured.last.text, contains('https://ornek.com/fis'));
  });
  testWidgets('active card opens only the attachments saved on that note',
      (tester) async {
    final now = DateTime.now();
    final note = NoteModel(
      id: 'preview',
      title: 'Not',
      contactId: 'assistant',
      contactName: 'Asistan',
      alarmTime: now.add(const Duration(hours: 2)),
      alarmId: 27,
      createdAt: now,
      updatedAt: now,
      voiceNotePath: 'recording.m4a',
      audioFilePath: 'picked.mp3',
      links: const ['https://example.org', 'bozuk bağlantı'],
      videoPaths: const ['movie.mp4'],
    );
    final cubit = NoteCubit(
        dbHelper: _FakeDb(),
        alarmCoordinator: const AlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync());
    addTearDown(cubit.close);
    await tester.pumpWidget(_wrapWithApp(
        NoteListContent(
            notes: [note],
            isActiveTab: true,
            emptyMessage: '',
            emptyDescription: ''),
        cubit: cubit));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('image_note_btn_preview')), findsNothing);
    expect(find.byKey(const Key('video_note_btn_preview')), findsOneWidget);
    await tester.tap(find.byKey(const Key('audio_note_btn_preview')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('link_note_btn_preview')));
    await tester.pumpAndSettle();
    expect(find.text('https://example.org'), findsOneWidget);
    await tester.tap(find.byTooltip(
        MaterialLocalizations.of(tester.element(find.byType(Dialog)))
            .nextPageTooltip));
    await tester.pumpAndSettle();
    await tester.tap(find.text('bozuk bağlantı'));
    await tester.pumpAndSettle();
    expect(find.text('call.linkOpenError'.tr()), findsOneWidget);
  });

  testWidgets('calendar, share and note colors require Premium',
      (tester) async {
    final premium = _TestPremium(false);
    addTearDown(premium.dispose);
    final captured = <ShareParams>[];
    var calendarCalls = 0;
    const channel = MethodChannel('com.notecaller.app/calendar_insert');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
      calendarCalls++;
      return {'opened': true, 'saved': false};
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));
    final now = DateTime.now();
    final note = NoteModel(
      id: 'gated',
      title: 'Not',
      textContent: 'Metin',
      contactId: 'a',
      contactName: 'Kişi',
      alarmTime: now.add(const Duration(hours: 1)),
      alarmId: 123,
      createdAt: now,
      updatedAt: now,
    );
    final cubit = NoteCubit(
        dbHelper: _FakeDb(),
        alarmCoordinator: const AlarmCoordinator(),
        widgetSyncHelper: _NoOpWidgetSync());
    addTearDown(cubit.close);
    await tester.pumpWidget(_wrapWithApp(
        NoteListContent(
          notes: [note],
          isActiveTab: true,
          emptyMessage: '',
          emptyDescription: '',
          premiumService: premium,
          shareService: NoteShareService(shareInvoker: (params) async {
            captured.add(params);
            return ShareResult.unavailable;
          }),
        ),
        cubit: cubit));
    await tester.pumpAndSettle();
    for (final key in [
      'calendar_note_btn_gated',
      'share_note_btn_gated',
      'note_color_btn_gated'
    ]) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      final rewardDialog = find.byKey(const Key('premium-reward-dialog'));
      expect(rewardDialog, findsOneWidget);
      expect(calendarCalls, 0);
      expect(captured, isEmpty);
      await tester.tap(find.byKey(const Key('premium-reward-decline')));
      await tester.pumpAndSettle();
    }
    premium.allowed = true;
    await tester.tap(find.byKey(const Key('calendar_note_btn_gated')));
    await tester.pumpAndSettle();
    expect(calendarCalls, 1);
    await tester.tap(find.byKey(const Key('share_note_btn_gated')));
    await tester.pumpAndSettle();
    expect(captured, hasLength(1));
    await tester.tap(find.byKey(const Key('note_color_btn_gated')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('premium-reward-dialog')), findsNothing);
    expect(find.byKey(const Key('note_color_default_gated')), findsOneWidget);
  });

  testWidgets(
      'ActiveNotesView narrow phone header aligns info, list, grid controls without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    VoiceCustomizationService().resetForTesting();
    final db = _FakeDb();
    final now = DateTime.now();
    db.store['narrow-note'] = NoteModel(
      id: 'narrow-note',
      title: 'Meeting',
      textContent: 'Prepare slides',
      contactId: 'manager',
      contactName: 'Manager',
      alarmTime: now.add(const Duration(hours: 2)),
      alarmId: 103,
      createdAt: now,
      updatedAt: now,
    );
    final cubit = NoteCubit(
      dbHelper: db,
      alarmCoordinator: const AlarmCoordinator(),
      widgetSyncHelper: _NoOpWidgetSync(),
    );
    addTearDown(cubit.close);
    await cubit.loadNotes(showLoading: false);

    await tester.pumpWidget(_wrapWithApp(
      const ActiveNotesView(),
      cubit: cubit,
      locale: const Locale('tr'),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.phone_in_talk_rounded), findsOneWidget);

    final infoFinder = find.byKey(const Key('active_notes_info_toggle_btn'));
    final listFinder = find.byKey(const ValueKey('notes-layout-list'));
    final gridFinder = find.byKey(const ValueKey('notes-layout-grid'));

    expect(infoFinder, findsOneWidget);
    expect(listFinder, findsOneWidget);
    expect(gridFinder, findsOneWidget);

    final listBtn = tester.widget<IconButton>(listFinder);
    final gridBtn = tester.widget<IconButton>(gridFinder);
    expect(listBtn.iconSize, 18);
    expect(gridBtn.iconSize, 18);

    final listSize = tester.getSize(listFinder);
    final gridSize = tester.getSize(gridFinder);
    expect(listSize.width, greaterThanOrEqualTo(48));
    expect(listSize.height, greaterThanOrEqualTo(48));
    expect(gridSize.width, greaterThanOrEqualTo(48));
    expect(gridSize.height, greaterThanOrEqualTo(48));

    final infoRect = tester.getRect(infoFinder);
    final listRect = tester.getRect(listFinder);
    final gridRect = tester.getRect(gridFinder);

    final brand = tester.getCenter(find.byIcon(Icons.phone_in_talk_rounded));
    expect(brand.dy, closeTo(infoRect.center.dy, 1));
    expect((infoRect.center.dy - listRect.center.dy).abs(), lessThan(1));
    expect((listRect.center.dy - gridRect.center.dy).abs(), lessThan(8));
    expect(infoRect.left, lessThan(listRect.left));
    expect(listRect.left, lessThan(gridRect.left));
    expect(gridRect.right, greaterThan(260));
    expect(gridRect.right, lessThanOrEqualTo(320));

    await tester.tap(gridFinder);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SliverGrid), findsOneWidget);
    final more = find.byKey(const Key('grid_note_show_more_narrow-note'));
    final copy = find.byKey(const Key('grid_note_copy_narrow-note'));
    expect(more.hitTestable(), findsOneWidget);
    expect(copy.hitTestable(), findsOneWidget);
    expect(tester.getRect(more).overlaps(tester.getRect(copy)), isFalse);

    await tester.tap(listFinder);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(SliverGrid), findsNothing);
  });
}
