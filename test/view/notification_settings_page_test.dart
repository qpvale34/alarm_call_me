import 'package:clock_analog/services/notification_settings_service.dart';
import 'package:clock_analog/view/settings_view/notification_settings_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel(
    'com.notecaller.app/notification_settings',
  );
  final service = NotificationSettingsService();
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service.resetForTesting();
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Finder control(String key) => find.byKey(Key(key));

  Future<void> reveal(WidgetTester tester, String key) =>
      tester.scrollUntilVisible(
        control(key),
        110,
        scrollable: find.byType(Scrollable).first,
      );

  Future<void> showPage(WidgetTester tester, {bool rtl = false}) async {
    await tester.runAsync(() => service.load());
    await tester.pumpWidget(
      NeumorphicTheme(
        child: MaterialApp(
          builder: (context, child) => Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(rtl ? 2 : 1),
              ),
              child: child!,
            ),
          ),
          home: const NotificationSettingsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('picks custom sound, resets it and respects sound toggle',
      (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickSound');
      return {
        'cancelled': false,
        'uri': 'content://media/internal/audio/media/42',
        'name': 'Bell',
      };
    });
    await showPage(tester);
    await tester.tap(control('notification_pick_sound'));
    await tester.pumpAndSettle();
    expect(find.text('Bell'), findsOneWidget);
    await tester.tap(control('notification_reset_sound'));
    await tester.pumpAndSettle();
    expect(find.text('System default'), findsOneWidget);
    await tester.tap(control('notification_sound_switch'));
    await tester.pumpAndSettle();
    expect(service.current.soundEnabled, isFalse);
    expect(
      tester
          .widget<NeumorphicButton>(control('notification_pick_sound'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('privacy toggles update sample and test sends one notification',
      (tester) async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });

    await showPage(tester);
    await reveal(tester, 'notification_title_switch');
    await tester.tap(control('notification_title_switch'));
    await tester.pumpAndSettle();
    await reveal(tester, 'notification_content_switch');
    await tester.tap(control('notification_content_switch'));
    await tester.pumpAndSettle();
    await reveal(tester, 'notification_test_button');
    expect(
      tester.widget<Text>(control('notification_preview_title')).data,
      'Notes Assistant reminder',
    );
    expect(
      tester.widget<Text>(control('notification_preview_body')).data,
      'You have a reminder.',
    );
    await tester.tap(control('notification_test_button'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'preview');
    expect(calls.single.arguments, {
      'title': 'Reminder: Water the plants',
      'body': 'Water the plants on the balcony.',
    });
    expect(find.text('Test notification sent.'), findsOneWidget);
  });

  testWidgets('supports narrow RTL layout and large text', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(300, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await showPage(tester, rtl: true);
    expect(tester.takeException(), isNull);
    await reveal(tester, 'notification_system_settings');
    expect(tester.takeException(), isNull);
    expect(
      Directionality.of(
          tester.element(control('notification_system_settings'))),
      TextDirection.rtl,
    );
  });
}
