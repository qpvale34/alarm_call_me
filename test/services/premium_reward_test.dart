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
  late DateTime now;
  late _RewardAd ad;
  late List<bool> widgetUpdates;

  PremiumService makeService() => PremiumService(
        purchaseProductId: '',
        ownerCode: 'owner-code-test-fixture',
        rewardAd: ad,
        now: () => now,
        publishEntitlement: (unlocked) async => widgetUpdates.add(unlocked),
      );

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    now = DateTime.utc(2026, 12, 14, 14);
    ad = _RewardAd();
    widgetUpdates = [];
  });

  test('one earned ad persists 30 minutes of Premium across service restarts',
      () async {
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
    expect(premium.unlocked, isTrue);
    expect(premium.permanentlyUnlocked, isFalse);
    expect(await premium.watchRewardAd(), PremiumRewardStatus.ignored);
    expect(ad.shows, 1);

    final expiry = now.add(const Duration(minutes: 30));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(expiryKey), expiry.millisecondsSinceEpoch);
    expect(prefs.getBool('premium_unlocked'), isNull);
    final restarted = makeService();
    addTearDown(restarted.dispose);
    await restarted.initialize();
    expect(restarted.rewardExpiry, expiry);
    expect(restarted.unlocked, isTrue);
  });

  test('reopening stays active just before and locks at 30-minute expiry',
      () async {
    final premium = makeService();
    addTearDown(premium.dispose);
    await premium.initialize();

    final claim = premium.watchRewardAd();
    await Future<void>.delayed(Duration.zero);
    ad.earn();
    ad.result.complete(PremiumRewardAdResult.dismissed);
    expect(await claim, PremiumRewardStatus.granted);

    now = now.add(const Duration(minutes: 29, seconds: 59));
    final justBefore = makeService();
    addTearDown(justBefore.dispose);
    await justBefore.initialize();
    expect(justBefore.unlocked, isTrue);

    now = now.add(const Duration(seconds: 1));
    final atExpiry = makeService();
    addTearDown(atExpiry.dispose);
    await atExpiry.initialize();
    expect(atExpiry.unlocked, isFalse);
    expect(atExpiry.rewardExpiry, isNull);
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

  testWidgets('an open app removes reward access exactly at expiry',
      (tester) async {
    const remaining = Duration(seconds: 5);
    SharedPreferences.setMockInitialValues({
      expiryKey: now.add(remaining).millisecondsSinceEpoch,
    });
    final premium = makeService();
    var expiryNotified = false;
    premium
        .addListener(() => expiryNotified = premium.ready && !premium.unlocked);
    await premium.initialize();
    expect(premium.unlocked, isTrue);
    expect(widgetUpdates, [true]);

    now = now.add(remaining);
    await tester.pump(remaining);
    expect(expiryNotified, isTrue);
    expect(premium.unlocked, isFalse);
    expect(premium.rewardExpiry, isNull);
    expect(widgetUpdates, [true, false]);
    premium.dispose();

    final restarted = makeService();
    await restarted.initialize();
    expect(restarted.unlocked, isFalse);
    restarted.dispose();
  });

  test('leaving Premium invalidates a reward ad still loading', () async {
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

  testWidgets('permanent access stays active when an existing reward expires',
      (tester) async {
    const remaining = Duration(seconds: 5);
    SharedPreferences.setMockInitialValues({
      expiryKey: now.add(remaining).millisecondsSinceEpoch,
    });
    final premium = makeService();
    expect(
        await premium.unlockWithOwnerCode('owner-code-test-fixture'), isTrue);
    expect(premium.permanentlyUnlocked, isTrue);

    now = now.add(remaining);
    await tester.pump(remaining);
    expect(premium.rewardExpiry, isNull);
    expect(premium.unlocked, isTrue);
    expect(widgetUpdates, [true, true, true]);
    premium.dispose();
  });
}
