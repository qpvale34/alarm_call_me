import 'dart:convert';
import 'dart:io';
import 'package:clock_analog/services/ad_consent_service.dart';
import 'package:clock_analog/services/app_update_service.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/home_view/app_update_notice.dart';
import 'package:clock_analog/view/home_view/notes_banner.dart';
import 'package:clock_analog/view/settings_view/app_update_page.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Translations extends AssetLoader {
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/${locale.languageCode}.json')
          .readAsStringSync()) as Map<String, dynamic>;
}

class _Channel implements AppUpdateChannel {
  Future<void> Function(MethodCall)? handler;
  final calls = <String>[];
  String status = 'available';
  @override
  Future<Object?> invokeMethod(String method, [Object? args]) async {
    calls.add(method);
    return method == 'complete'
        ? true
        : {'status': method == 'start' ? 'downloading' : status};
  }

  @override
  void setMethodCallHandler(Future<void> Function(MethodCall)? handler) =>
      this.handler = handler;
  Future<void> emit(String status) async {
    this.status = status;
    await handler?.call(MethodCall('statusChanged', {'status': status}));
  }
}

class _Prefs implements AppUpdatePreferences {
  @override
  Future<int?> getInt(String key) async => null;
  @override
  Future<void> setInt(String key, int value) async {}
}

class _PendingConsent extends ChangeNotifier implements AdConsentService {
  int requests = 0;

  @override
  bool get canRequestAds => false;

  @override
  Future<void> requestConsent() async {
    requests++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected ad request: ${invocation.memberName}');
}

Future<void> _mount(WidgetTester tester, Widget child,
    {String locale = 'tr'}) async {
  await tester.pumpWidget(EasyLocalization(
    key: ValueKey(locale),
    supportedLocales: [Locale(locale)],
    startLocale: Locale(locale),
    saveLocale: false,
    path: 'assets/translations',
    assetLoader: _Translations(),
    child: Builder(
        builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: Scaffold(body: child))),
  ));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets(
      'download needs a tap; downloaded update needs restart confirmation',
      (tester) async {
    final channel = _Channel();
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    await channel.emit('available');
    await _mount(tester, AppUpdateNotice(service: service));
    expect(channel.calls, isEmpty);
    await tester.tap(find.byKey(const Key('app_update_action')));
    await tester.pumpAndSettle();
    expect(channel.calls, ['start']);
    expect(find.text('Güncelleme indiriliyor.'), findsOneWidget);
    await channel.emit('downloaded');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('app_update_action')));
    await tester.pumpAndSettle();
    expect(channel.calls, ['start']);
    await tester.tap(find.text('İptal'));
    await tester.pumpAndSettle();
    expect(channel.calls, ['start']);
    await tester.tap(find.byKey(const Key('app_update_action')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Yeniden başlat')));
    await tester.pumpAndSettle();
    expect(channel.calls, ['start', 'complete']);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets('test banner yields to the keyboard, updates and Premium',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final channel = _Channel();
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    final consent = _PendingConsent();
    final premium = PremiumService(
      ownerCode: 'temporary-fixture',
      publishEntitlement: (_) async {},
    );
    addTearDown(service.dispose);
    addTearDown(premium.dispose);
    addTearDown(consent.dispose);
    await premium.initialize();
    await _mount(
        tester,
        AppUpdateNotice(
          service: service,
          fallback: NotesBanner(service: premium, consent: consent),
        ));
    final banner = find.byKey(const Key('notes_test_banner'));
    expect(banner, findsOneWidget);
    expect(tester.getSize(banner), const Size(320, 50));
    expect(consent.requests, 1);
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    await channel.emit('available');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('app_update_notice')), findsOneWidget);
    expect(banner, findsNothing);
    await channel.emit('current');
    await tester.pumpAndSettle();
    expect(banner, findsOneWidget);
    await premium.unlockWithOwnerCode('temporary-fixture');
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('unavailable state stays silent on home', (tester) async {
    final service = AppUpdateService(channel: _Channel(), prefs: _Prefs());
    await _mount(tester, AppUpdateNotice(service: service));
    expect(find.byKey(const Key('app_update_notice')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });

  testWidgets(
      'narrow English update page localizes status and scrolls without overflow',
      (tester) async {
    tester.view.physicalSize = const Size(320, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final channel = _Channel()..status = 'current';
    final service = AppUpdateService(
        channel: channel, prefs: _Prefs(), eligibility: () async => true);
    await _mount(tester, AppUpdatePage(service: service), locale: 'en');
    expect(find.text('Up to date'), findsOneWidget);
    final action = find.byKey(const Key('app_update_page_action'));
    final theme = Theme.of(tester.element(action));
    expect(tester.widget<NeumorphicButton>(action).style?.color,
        theme.scaffoldBackgroundColor);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(channel.calls, ['check', 'check']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    service.dispose();
  });
}
