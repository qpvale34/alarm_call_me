import 'dart:async';

import 'package:clock_analog/services/premium_reward_ad.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RewardAd extends PremiumRewardAd {
  @override
  bool available = true;
  int shows = 0;
  late VoidCallback earn;
  late bool Function() showAllowed;
  late Completer<PremiumRewardAdResult> result;

  @override
  Future<PremiumRewardAdResult> show({
    required VoidCallback onEarned,
    required bool Function() canShow,
  }) {
    shows++;
    earn = onEarned;
    showAllowed = canShow;
    result = Completer();
    return result.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const expiryKey = 'premium_reward_expires_at';
  const futureExpiry = 4102444800000;
  late _RewardAd ad;
  late List<bool> widgetUpdates;

  PremiumService makeService() => PremiumService(
        purchaseProductId: '',
        rewardAd: ad,
        publishEntitlement: (unlocked) async => widgetUpdates.add(unlocked),
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ad = _RewardAd();
    widgetUpdates = [];
  });

  test('completed support ads can repeat without unlocking Premium', () async {
    final premium = makeService();
    addTearDown(premium.dispose);
    await premium.initialize();
    expect(ad.shows, 0);

    final claim = premium.watchRewardAd();
    await Future<void>.delayed(Duration.zero);
    expect(premium.rewardAdBusy, isTrue);
    expect(await premium.watchRewardAd(), PremiumRewardStatus.ignored);
    expect(premium.unlocked, isFalse);
    ad.earn();
    ad.earn();
    ad.result.complete(PremiumRewardAdResult.dismissed);
    expect(await claim, PremiumRewardStatus.granted);
    expect(premium.rewardAdBusy, isFalse);
    expect(premium.unlocked, isFalse);
    expect(premium.permanentlyUnlocked, isFalse);
    expect(ad.shows, 1);

    final repeat = premium.watchRewardAd();
    await Future<void>.delayed(Duration.zero);
    expect(ad.shows, 2);
    ad.earn();
    ad.result.complete(PremiumRewardAdResult.dismissed);
    expect(await repeat, PremiumRewardStatus.granted);
    expect(premium.unlocked, isFalse);
    expect(widgetUpdates, [false]);
    expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    final restarted = makeService();
    addTearDown(restarted.dispose);
    await restarted.initialize();
    expect(restarted.unlocked, isFalse);
  });

  test('legacy reward expiry does not grant access', () async {
    SharedPreferences.setMockInitialValues({expiryKey: futureExpiry});
    final premium = makeService();
    addTearDown(premium.dispose);
    await premium.initialize();
    expect(premium.unlocked, isFalse);
    expect(widgetUpdates, [false]);
  });

  test('unavailable and closed ads grant nothing and allow retry', () async {
    final premium = makeService();
    addTearDown(premium.dispose);
    ad.available = false;
    expect(await premium.watchRewardAd(), PremiumRewardStatus.unavailable);
    expect(ad.shows, 0);
    ad.available = true;

    final unavailable = premium.watchRewardAd();
    await Future<void>.delayed(Duration.zero);
    ad.result.complete(PremiumRewardAdResult.unavailable);
    expect(await unavailable, PremiumRewardStatus.unavailable);
    expect(premium.unlocked, isFalse);

    final dismissed = premium.watchRewardAd();
    await Future<void>.delayed(Duration.zero);
    ad.result.complete(PremiumRewardAdResult.dismissed);
    expect(await dismissed, PremiumRewardStatus.dismissed);
    ad.earn();
    expect(premium.unlocked, isFalse);
    expect((await SharedPreferences.getInstance()).getInt(expiryKey), isNull);
  });

  test('leaving Premium invalidates a support ad still loading', () async {
    final premium = makeService();
    addTearDown(premium.dispose);
    await premium.initialize();
    var viewingPremium = true;
    final pending = premium.watchRewardAd(canShow: () => viewingPremium);
    await Future<void>.delayed(Duration.zero);
    expect(ad.showAllowed(), isTrue);
    viewingPremium = false;
    expect(ad.showAllowed(), isFalse);
    ad.result.complete(PremiumRewardAdResult.unavailable);
    expect(await pending, PremiumRewardStatus.unavailable);
    expect(premium.unlocked, isFalse);
  });

  test('permanent access survives a legacy reward expiry', () async {
    SharedPreferences.setMockInitialValues({
      'premium_unlocked': true,
      expiryKey: futureExpiry,
    });
    final premium = makeService();
    addTearDown(premium.dispose);
    await premium.initialize();
    expect(premium.permanentlyUnlocked, isTrue);
    expect(premium.unlocked, isTrue);
    expect(await premium.watchRewardAd(), PremiumRewardStatus.ignored);
    expect(ad.shows, 0);
    expect(widgetUpdates, [true]);
  });
}
