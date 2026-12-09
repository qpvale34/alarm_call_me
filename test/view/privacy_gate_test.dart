import 'package:clock_analog/services/privacy_service.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/common_widget/privacy_gate.dart';
import 'package:clock_analog/view/settings_view/privacy_settings_page.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('privacy controls and icon badges use the settings surface',
      (tester) async {
    const background = Color(0xFFE0E5EC);
    final service = PrivacyService();
    addTearDown(service.dispose);
    await tester.pumpWidget(
      NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Colors.black),
        child: MaterialApp(
          theme: ThemeData(scaffoldBackgroundColor: background),
          home: PrivacySettingsPage(service: service),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final surfaces = find.byType(Neumorphic);
    expect(surfaces, findsNWidgets(2));
    for (final surface in tester.widgetList<Neumorphic>(surfaces)) {
      expect(surface.style?.color, background);
    }

    final badges = find.byType(NeumorphicIconBadge);
    expect(badges, findsNWidgets(2));
    for (final badge in tester.widgetList<NeumorphicIconBadge>(badges)) {
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byWidget(badge),
          matching: find.byType(DecoratedBox),
        ),
      );
      expect((box.decoration as BoxDecoration).color, background);
    }
  });

  testWidgets(
      'blocks Back, bypasses for a call, and relocks after backgrounding', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'privacy_lock_enabled': true});
    await EasyLocalization.ensureInitialized();
    const channel = MethodChannel('test/privacy_gate');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'getEnabled' || 'authenticate' => true,
        'getWidgetPrivacyMode' => 'full',
        _ => throw StateError('Unexpected call ${call.method}'),
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final service = PrivacyService(channel: channel);
    final callActive = ValueNotifier(false);
    final backObserver =
        PrivacyBackObserver(service: service, callActive: callActive);
    final navigator = GlobalKey<NavigatorState>();

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('en')],
        startLocale: const Locale('en'),
        path: 'assets/translations',
        assetLoader: const _PrivacyTranslations(),
        child: Builder(
          builder: (context) => MaterialApp(
            navigatorKey: navigator,
            navigatorObservers: [backObserver],
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            builder: (context, child) => PrivacyGate(
              service: service,
              callActive: callActive,
              child: child!,
            ),
            home: const Scaffold(body: Text('Private notes')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Private notes'), findsNothing);

    final details = MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Private details')),
    );
    navigator.currentState!.push(details);
    await tester.pumpAndSettle();
    await navigator.currentState!.maybePop();
    expect(details.isCurrent, isTrue);
    expect(find.text('Private details'), findsNothing);

    final call = PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          const Scaffold(body: Text('Incoming call')),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
    navigator.currentState!.push(call);
    callActive.value = true;
    await tester.pumpAndSettle();
    expect(find.text('Incoming call'), findsOneWidget);
    expect(find.text('Private details'), findsNothing);

    navigator.currentState!.pop();
    callActive.value = false;
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsNothing);

    await tester.tap(find.text('Unlock'));
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsNothing);
    expect(find.text('Unlock'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    backObserver.dispose();
    callActive.dispose();
    service.dispose();
  });
}

class _PrivacyTranslations extends AssetLoader {
  const _PrivacyTranslations();

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async => {
        'privacyUnlock': 'Unlock',
        'privacyLocked': 'NoteCaller is locked',
        'privacyLoading': 'Loading',
        'privacyUnlockReason': 'Unlock NoteCaller',
        'privacyCancel': 'Cancel',
      };
}
