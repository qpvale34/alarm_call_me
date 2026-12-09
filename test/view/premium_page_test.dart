import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui show TextDirection;

import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:clock_analog/view/settings_view/premium_unlock_celebration.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/settings_view/settings_view.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart'
    show Neumorphic;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _ArabicTranslations extends AssetLoader {
  const _ArabicTranslations(this.translations);

  final Map<String, dynamic> translations;

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      translations;
}

const _testOwnerCode = 'owner-code-test-fixture';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('narrow RTL settings open Premium and apply the demo code', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final premium = PremiumService(
      ownerCode: _testOwnerCode,
      publishEntitlement: (_) async {},
    );
    addTearDown(premium.dispose);

    final translations = jsonDecode(
      File('assets/translations/ar.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('ar')],
        startLocale: const Locale('ar'),
        saveLocale: false,
        path: 'assets/translations',
        assetLoader: _ArabicTranslations(translations),
        child: Builder(
          builder: (context) => MaterialApp(
            locale: context.locale,
            supportedLocales: context.supportedLocales,
            localizationsDelegates: context.localizationDelegates,
            home: Scaffold(body: SettingsView(premiumService: premium)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tile = find.byKey(const Key('settings_tab_premium'));
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();

    final page = find.byType(PremiumPage);
    expect(page, findsOneWidget);
    expect(Directionality.of(tester.element(page)), ui.TextDirection.rtl);
    expect(find.text('أداة الملاحظات'), findsOneWidget);
    expect(find.text('أداة تدوين الملاحظات السريع'), findsOneWidget);
    expect(find.text('تصفح بلا إعلانات'), findsOneWidget);

    final field = find.byType(TextField);
    await tester.scrollUntilVisible(field, 120);
    await tester.enterText(field, '000000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('الرمز غير صالح.'), findsOneWidget);

    await tester.enterText(field, _testOwnerCode);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(find.byKey(const Key('premium_unlock_celebration')), findsOneWidget);
    await tester.tap(find.byKey(const Key('premium_unlock_celebration_close')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('premium_active_status')),
      -200,
    );
    expect(find.text('مفعّل'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final backLabel =
        MaterialLocalizations.of(tester.element(page)).backButtonTooltip;
    await tester.tap(find.byTooltip(backLabel));
    await tester.pumpAndSettle();
    expect(tile, findsOneWidget);
    expect(find.text('مفعّل'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('hides the owner code field when no code is configured',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final service = PremiumService(
      purchaseProductId: '',
      ownerCode: '',
      publishEntitlement: (_) async {},
    );
    addTearDown(service.dispose);

    await tester.pumpWidget(MaterialApp(home: PremiumPage(service: service)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('premium.playUnavailable'.tr()),
      200,
    );
    expect(find.byType(TextField, skipOffstage: false), findsNothing);
  });

  testWidgets(
    'shows unlock celebration only on a locked to unlocked transition',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = PremiumService(
        ownerCode: _testOwnerCode,
        publishEntitlement: (_) async {},
      );
      addTearDown(service.dispose);

      await tester.pumpWidget(MaterialApp(home: PremiumPage(service: service)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('premium_unlock_celebration')), findsNothing);
      expect(find.byKey(const Key('premium_active_status')), findsNothing);

      await service.unlockWithOwnerCode(_testOwnerCode);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        find.byKey(const Key('premium_unlock_celebration')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const Key('premium_unlock_celebration_close')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('premium_unlock_celebration')), findsNothing);
      expect(find.byKey(const Key('premium_active_status')), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      final alreadyPremium = PremiumService(publishEntitlement: (_) async {});
      addTearDown(alreadyPremium.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: PremiumPage(
            key: const Key('already_premium_page'),
            service: alreadyPremium,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(alreadyPremium.unlocked, isTrue);
      expect(find.byKey(const Key('premium_unlock_celebration')), findsNothing);
      expect(find.byKey(const Key('premium_active_status')), findsOneWidget);
      expect(find.byType(TextField), findsNothing);

      tester.view.physicalSize = const Size(320, 240);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: PremiumUnlockCelebration(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('premium_unlock_celebration')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'features have separate themed cards and unlocked cards lose badges',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final service = PremiumService(
        ownerCode: _testOwnerCode,
        publishEntitlement: (_) async {},
      );
      addTearDown(service.dispose);
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: PremiumPage(service: service),
          ),
        ),
      );
      await tester.pumpAndSettle();
      const features = [
        'notesWidget',
        'quickWidget',
        'noAds',
        'selectedText',
        'shareContent',
        'noteTools',
        'backupAndImport',
      ];
      final cards = <Element>{};
      for (final feature in features) {
        final section = find.byKey(Key('premium_feature_$feature'));
        final tile = find.descendant(
          of: section,
          matching: find.byType(ListTile),
        );
        final card = find.ancestor(of: tile, matching: find.byType(Neumorphic));
        expect(card, findsOneWidget);
        cards.add(tester.element(card));
        final style = tester.widget<Neumorphic>(card).style!;
        expect(style.depth, greaterThan(0));
        expect(
          style.color,
          Theme.of(tester.element(tile)).scaffoldBackgroundColor,
        );
      }
      expect(cards.length, features.length);
      expect(
        find.byIcon(Icons.workspace_premium_rounded),
        findsNWidgets(features.length),
      );
      await service.unlockWithOwnerCode(_testOwnerCode);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(
        find.byKey(const Key('premium_unlock_celebration_close')),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.workspace_premium_rounded), findsNothing);
      expect(find.byKey(const Key('premium_active_status')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
