import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui show TextDirection;

import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/settings_view/settings_subpages.dart';
import 'package:clock_analog/view/settings_view/settings_view.dart';
import 'package:clock_analog/view/settings_view/sound_settings_page.dart';
import 'package:clock_analog/view/settings_view/voice_and_customization_panel.dart';
import 'package:easy_localization/easy_localization.dart';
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

class _FakePermissionService implements PermissionService {
  int statusReads = 0;

  @override
  Future<Map<String, bool>> getPermissionStatuses() async {
    statusReads++;
    return <String, bool>{
      'microphone': true,
      'notification': true,
      'exactAlarm': true,
      'batteryOptimization': true,
      'camera': true,
      'fullScreenIntent': true,
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

late Map<String, dynamic> _trJson;

Widget _wrapApp(
  Widget home, {
  Locale locale = const Locale('tr'),
  double scale = 1,
  Map<String, dynamic>? translations,
}) {
  return EasyLocalization(
    supportedLocales: const <Locale>[Locale('tr'), Locale('en')],
    path: 'assets/translations',
    fallbackLocale: const Locale('tr'),
    startLocale: locale,
    assetLoader: _MemAssetLoader(translations ?? _trJson),
    saveLocale: false,
    child: NeumorphicTheme(
      theme: const NeumorphicThemeData(baseColor: Color(0xFFE0E5EC)),
      child: Builder(
        builder: (ctx) => MaterialApp(
          localizationsDelegates: ctx.localizationDelegates,
          supportedLocales: ctx.supportedLocales,
          locale: ctx.locale,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: const Color(0xFFE0E5EC),
          ),
          home: home,
        ),
      ),
    ),
  );
}

Finder _group(String name) => find.byKey(Key('settings_group_$name'));
Finder _dialog(String name) => find.byKey(Key('settings_dialog_$name'));
Finder _tab(String name) => find.byKey(Key('settings_tab_$name'));

Future<void> _openGroup(WidgetTester tester, String name) async {
  final group = _group(name);
  await tester.scrollUntilVisible(
    group,
    90,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(group);
  await tester.pumpAndSettle();
}

Widget _hub() => Scaffold(
      body: SettingsView(
        prefsService: VoiceCustomizationService()..resetForTesting(),
        permissionService: _FakePermissionService(),
      ),
    );

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    _trJson = jsonDecode(
      File('assets/translations/tr.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('each category shows its own settings in a dialog', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_wrapApp(_hub()));
    await tester.pumpAndSettle();

    const leaves = {
      'sound': ['voice', 'sound', 'notifications', 'personalization'],
      'security': ['alarm_health', 'permissions', 'privacy'],
      'data': ['backup', 'trash', 'data_cleanup'],
      'app': ['language', 'app_update'],
      'support': [
        'support_help',
        'support_feedback',
        'support_terms',
        'support_privacy',
        'support_share',
        'support_otherApps',
      ],
    };

    for (final entry in leaves.entries) {
      for (final leaf in entry.value) {
        expect(_tab(leaf), findsNothing);
      }

      await _openGroup(tester, entry.key);
      final dialog = _dialog(entry.key);
      expect(dialog, findsOneWidget);
      for (final leaf in entry.value) {
        expect(
          find.descendant(of: dialog, matching: _tab(leaf)),
          findsOneWidget,
        );
      }
      Navigator.of(tester.element(dialog)).pop();
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
    }
  });

  testWidgets('help opens feedback and offers email copy if launch fails', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    Uri? openedUri;
    String? clipboardText;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      openedUri = Uri.parse((call.arguments as Map)['url'] as String);
      return false;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(launcher, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await tester.pumpWidget(_wrapApp(_hub()));
    await tester.pumpAndSettle();
    await _openGroup(tester, 'support');
    await tester.tap(_tab('support_help'));
    await tester.pumpAndSettle();
    expect(find.text('Not oluşturma'), findsOneWidget);
    await tester.tap(find.text('Geri bildirim gönder'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('E-posta uygulamasını aç'));
    await tester.pumpAndSettle();
    expect(openedUri?.scheme, 'mailto');
    expect(openedUri?.path, 'not.asistani@gmail.com');
    expect(
        openedUri?.queryParameters['subject'], 'Not Asistanı geri bildirimi');
    expect(
        find.textContaining('E-posta uygulaması açılamadı.'), findsOneWidget);

    await tester.tap(find.text('E-posta adresini kopyala'));
    await tester.pumpAndSettle();
    expect(clipboardText, 'not.asistani@gmail.com');
    expect(find.text('E-posta adresi kopyalandı.'), findsOneWidget);
  });

  testWidgets('share app sends the production Play Store link', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    String? sharedText;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'share');
      sharedText = (call.arguments as Map)['text'] as String;
      return 'chosen_target';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(_wrapApp(_hub()));
    await tester.pumpAndSettle();
    await _openGroup(tester, 'support');
    await tester.ensureVisible(_tab('support_share'));
    await tester.tap(_tab('support_share'));
    await tester.pumpAndSettle();
    await tester
        .tap(find.byWidgetPredicate((widget) => widget is FilledButton));
    await tester.pumpAndSettle();

    expect(
      sharedText,
      'Not Asistanı’nı Google Play’de deneyin\n'
      'https://play.google.com/store/apps/details?id=com.notecaller.app',
    );
  });

  testWidgets('reader opens from Sound without Premium and returns to Sound', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'premium_unlocked': false});
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('flutter_tts');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getVoices') return <Object>[];
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(_wrapApp(_hub()));
    await tester.pumpAndSettle();

    expect(_tab('voice'), findsNothing);
    await _openGroup(tester, 'sound');
    await tester.ensureVisible(_tab('voice'));
    await tester.tap(_tab('voice'));
    await tester.pumpAndSettle();
    expect(find.byType(VoiceAndCustomizationPanel), findsOneWidget);

    final back = find.byKey(const Key('settings_subpage_back_btn'));
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(_dialog('sound'), findsOneWidget);
    expect(_tab('voice'), findsOneWidget);

    await tester.ensureVisible(_tab('sound'));
    await tester.tap(_tab('sound'));
    await tester.pumpAndSettle();
    final sound = find.byType(SoundSettingsPage);
    expect(sound, findsOneWidget);
    final backLabel =
        MaterialLocalizations.of(tester.element(sound)).backButtonTooltip;
    await tester.tap(find.byTooltip(backLabel));
    await tester.pumpAndSettle();

    final dialog = _dialog('sound');
    expect(dialog, findsOneWidget);
    Navigator.of(tester.element(dialog)).pop();
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(_group('sound'), findsOneWidget);
  });

  testWidgets('category dialogs fit narrow English screens with large text', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _wrapApp(
        _hub(),
        locale: const Locale('en'),
        scale: 1.5,
      ),
    );
    await tester.pumpAndSettle();

    for (final group in ['sound', 'security', 'data', 'app', 'support']) {
      await _openGroup(tester, group);
      final dialog = _dialog(group);
      expect(Directionality.of(tester.element(dialog)), ui.TextDirection.ltr);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(dialog)).pop();
      await tester.pumpAndSettle();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('settings hub scales content without losing small-screen scroll',
      (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_wrapApp(_hub()));
    await tester.pumpAndSettle();

    // Wide layouts stay readable instead of stretching cards across the
    // whole desktop viewport.
    expect(tester.getSize(_group('sound')).width, lessThanOrEqualTo(760));

    await tester.binding.setSurfaceSize(const Size(320, 480));
    await tester.pumpAndSettle();
    final scrollable =
        tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scrollable.position.maxScrollExtent, greaterThan(0));
    expect(tester.takeException(), isNull);

    await tester.binding.setSurfaceSize(const Size(400, 900));
    await tester.pumpAndSettle();
    final largeScrollable =
        tester.state<ScrollableState>(find.byType(Scrollable).first);
    largeScrollable.position.jumpTo(largeScrollable.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final lastGroup = tester.getRect(_group('support'));
    expect(lastGroup.bottom,
        closeTo(tester.getRect(find.byType(Scrollable)).bottom - 14, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scrolling reuses the existing settings category tiles', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_wrapApp(_hub()));
    await tester.pumpAndSettle();

    final scrollable = tester.state<ScrollableState>(find.byType(Scrollable));
    final category = _group('sound');
    final tile = tester.widget(category);
    expect(scrollable.position.maxScrollExtent, greaterThan(0));

    scrollable.position.jumpTo(scrollable.position.maxScrollExtent / 2);
    await tester.pump();

    expect(tester.widget(category), same(tile));
  });

  testWidgets('personalization picker saves the default quick-note time', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      _wrapApp(
        PersonalizationSettingsPage(
          prefsService: VoiceCustomizationService()..resetForTesting(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('settings_quick_note_default_time'));
    expect(find.byKey(const Key('settings_quick_note_morning_time')),
        findsNothing);
    expect(find.byKey(const Key('settings_quick_note_evening_time')),
        findsNothing);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final dialog = find.byType(TimePickerDialog);
    expect(
      tester.widget<TimePickerDialog>(dialog).initialTime,
      const TimeOfDay(hour: 10, minute: 0),
    );
    const selected = TimeOfDay(hour: 8, minute: 35);
    Navigator.of(tester.element(dialog)).pop(selected);
    await tester.pumpAndSettle();
    expect(await QuickNotePreferences.load(), selected);
    expect(
      find.descendant(
        of: tile,
        matching: find.text(selected.format(tester.element(tile))),
      ),
      findsOneWidget,
    );
  });

  testWidgets('personalization loads preferences without initializing voices', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'pref_call_auto_start_read': false,
    });
    final prefsService = VoiceCustomizationService()..resetForTesting();
    var systemVoiceReads = 0;
    await tester.pumpWidget(
      _wrapApp(
        Scaffold(
          body: SingleChildScrollView(
            child: VoiceAndCustomizationPanel(
              section: VoiceCustomizationSection.callAndEditor,
              prefsService: prefsService,
              systemVoicesLoader: (
                  {languageFilter, offlineOnly = false}) async {
                systemVoiceReads++;
                return [];
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final autoStart = find.descendant(
      of: find.byKey(const Key('auto_start_reading_switch')),
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(autoStart).value, isFalse);
    expect(systemVoiceReads, 0);
  });
}
