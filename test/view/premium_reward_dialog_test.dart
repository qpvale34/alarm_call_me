import 'dart:async';

import 'package:clock_analog/services/premium_reward_ad.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'package:clock_analog/view/common_widget/support_dialog.dart';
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

  late _RewardAd ad;
  late PremiumService premium;

  Future<GlobalKey<NavigatorState>> pumpNavigator(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    ad = _RewardAd();
    premium = PremiumService(
      purchaseProductId: '',
      ownerCode: 'fixture',
      rewardAd: ad,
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

  testWidgets('duplicate premium gates do not offer a temporary unlock',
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

    expect(ad.shows, 0);
  });

  testWidgets(
      'every free save offers ad left, Premium right and free save below',
      (tester) async {
    final navigator = await pumpNavigator(tester);
    final context = navigator.currentState!.overlay!.context;
    for (final choice in SupportChoice.values) {
      final result = chooseSupport(context, premium);
      await tester.pumpAndSettle();
      final left = tester.getCenter(find.byKey(const Key('support_ad')));
      final right = tester.getCenter(find.byKey(const Key('support_premium')));
      final below = tester.getCenter(find.byKey(const Key('support_skip')));
      expect(left.dx, lessThan(right.dx));
      expect(left.dy, closeTo(right.dy, 1));
      expect(below.dy, greaterThan(left.dy));
      await tester.tap(find.byKey(Key('support_${choice.name}')));
      await tester.pumpAndSettle();
      expect(await result, choice);
    }
    expect(await premium.unlockWithOwnerCode('fixture'), isTrue);
    expect(await chooseSupport(context, premium), SupportChoice.skip);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('support_dialog')), findsNothing);
    expect(ad.shows, 0);
  });
}
