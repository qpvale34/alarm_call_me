import 'dart:async';

import 'package:clock_analog/services/premium_reward_ad.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RewardAd extends PremiumRewardAd {
  @override
  bool available = true;
  int shows = 0;
  late VoidCallback earn;
  late Completer<PremiumRewardAdResult> result;

  @override
  Future<PremiumRewardAdResult> show({
    required VoidCallback onEarned,
    required bool Function() canShow,
  }) {
    shows++;
    earn = onEarned;
    result = Completer<PremiumRewardAdResult>();
    return result.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late DateTime now;
  late _RewardAd ad;
  late PremiumService premium;

  Future<GlobalKey<NavigatorState>> pumpNavigator(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 14, 14);
    ad = _RewardAd();
    premium = PremiumService(
      purchaseProductId: '',
      ownerCode: '',
      rewardAd: ad,
      now: () => now,
      publishEntitlement: (_) async {},
    );
    addTearDown(premium.dispose);
    await premium.initialize();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      home: const Scaffold(body: Text('Home')),
    ));
    return navigator;
  }

  testWidgets('decline returns false and does not run gated action',
      (tester) async {
    final navigator = await pumpNavigator(tester);
    var actionRuns = 0;
    final access =
        ensurePremiumAccess(navigator.currentState!, service: premium)
            .then((allowed) {
      if (allowed) actionRuns++;
      return allowed;
    });

    await tester.pumpAndSettle();
    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('premium-reward-decline')));
    await tester.pumpAndSettle();

    expect(await access, isFalse);
    expect(actionRuns, 0);
    expect(ad.shows, 0);
  });

  testWidgets(
      'dismiss then retry grants exactly 30 minutes and runs action once',
      (tester) async {
    final navigator = await pumpNavigator(tester);
    var actionRuns = 0;
    Future<bool> request() async {
      final allowed = await ensurePremiumAccess(
        navigator.currentState!,
        service: premium,
      );
      if (allowed) actionRuns++;
      return allowed;
    }

    final firstAttempt = request();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    final duplicateAttempt = request();
    await tester.pump();
    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await firstAttempt, isFalse);
    expect(await duplicateAttempt, isFalse);
    expect(actionRuns, 0);

    final retry = request();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('premium-reward-accept')));
    await tester.pump();
    expect(ad.shows, 1);
    expect(premium.unlocked, isFalse);

    ad.result.complete(PremiumRewardAdResult.dismissed);
    await tester.pumpAndSettle();
    expect(premium.unlocked, isFalse);
    expect(actionRuns, 0);

    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('premium-reward-accept')));
    await tester.pump();
    await tester.pump();
    expect(ad.shows, 2);
    ad.earn();
    ad.result.complete(PremiumRewardAdResult.dismissed);
    await tester.pumpAndSettle();
    expect(await retry, isTrue);
    expect(premium.rewardExpiry, now.add(const Duration(minutes: 30)));
    expect(premium.permanentlyUnlocked, isFalse);
    expect(actionRuns, 1);
    expect(ad.shows, 2);

    now = now.add(const Duration(minutes: 30));
    await tester.pump(const Duration(minutes: 30));
    expect(premium.unlocked, isFalse);
    expect(premium.rewardExpiry, isNull);
  });

  testWidgets('unavailable ad leaves access locked and can be retried',
      (tester) async {
    final navigator = await pumpNavigator(tester);
    ad.available = false;
    final unavailable = ensurePremiumAccess(
      navigator.currentState!,
      service: premium,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('premium-reward-accept')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('premium-reward-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const Key('premium-reward-decline')));
    await tester.pumpAndSettle();
    expect(await unavailable, isFalse);
    expect(premium.unlocked, isFalse);
    expect(ad.shows, 0);
  });
}
