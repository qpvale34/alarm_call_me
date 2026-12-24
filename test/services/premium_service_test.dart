import 'dart:async';

import 'package:clock_analog/services/ad_policy.dart';
import 'package:clock_analog/services/deep_link_router.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart';
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _productId = 'notecaller_premium';

class _FakePlayStore implements InAppPurchase {
  final updates = StreamController<List<PurchaseDetails>>.broadcast();
  final completed = <PurchaseDetails>[];
  final ProductDetails product = ProductDetails(
    id: _productId,
    title: 'Premium',
    description: 'Premium',
    price: '₺99.99',
    rawPrice: 99.99,
    currencyCode: 'TRY',
  );

  PurchaseDetails? restoration;
  PurchaseParam? launchedPurchase;
  bool queryFails = false;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => updates.stream;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> ids) async {
    if (queryFails) throw StateError('Store unreachable');
    return ProductDetailsResponse(
      productDetails: ids.contains(product.id) ? [product] : [],
      notFoundIDs: [],
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    launchedPurchase = purchaseParam;
    return true;
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    final purchase = restoration;
    updates.add(purchase == null ? [] : [purchase]);
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PurchaseDetails _purchase(
  PurchaseStatus status, {
  String productId = _productId,
  String token = 'test-token',
  PurchaseStateWrapper playState = PurchaseStateWrapper.purchased,
}) {
  final wrapper = PurchaseWrapper(
    orderId: 'demo-order',
    packageName: 'com.notecaller.app',
    purchaseTime: 123,
    purchaseToken: token,
    signature: 'demo-signature',
    products: [productId],
    isAutoRenewing: false,
    originalJson: '{}',
    isAcknowledged: false,
    purchaseState: playState,
  );
  return GooglePlayPurchaseDetails.fromPurchase(wrapper).single
    ..status = status
    ..pendingCompletePurchase =
        status == PurchaseStatus.purchased || status == PurchaseStatus.restored;
}

const _testOwnerCode = 'owner-code-test-fixture';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlayStore billing;
  late PremiumService premium;
  late List<bool> widgetUpdates;

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    billing = _FakePlayStore();
    widgetUpdates = [];
    premium = PremiumService(
      billing: billing,
      ownerCode: _testOwnerCode,
      purchaseProductId: _productId,
      publishEntitlement: (unlocked) async => widgetUpdates.add(unlocked),
    );
  });

  tearDown(() async {
    premium.dispose();
    await billing.updates.close();
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> emit(PurchaseDetails purchase) async {
    billing.updates.add([purchase]);
    await Future<void>.delayed(Duration.zero);
  }

  test('rejects owner unlock when no owner code is configured', () async {
    final unconfigured = PremiumService(
      purchaseProductId: '',
      ownerCode: '',
      publishEntitlement: (_) async {},
    );
    addTearDown(unconfigured.dispose);

    expect(unconfigured.ownerCodeAvailable, isFalse);
    expect(await unconfigured.unlockWithOwnerCode(''), isFalse);
    expect(await unconfigured.unlockWithOwnerCode(_testOwnerCode), isFalse);
    expect(unconfigured.unlocked, isFalse);
  });

  test('default dev owner code 123456 unlocks and rejects invalid codes',
      () async {
    final defaultService = PremiumService(
      purchaseProductId: '',
      publishEntitlement: (unlocked) async => widgetUpdates.add(unlocked),
    );
    addTearDown(defaultService.dispose);

    await defaultService.initialize();
    expect(defaultService.ownerCodeAvailable, isTrue);
    expect(await defaultService.unlockWithOwnerCode('000000'), isFalse);
    expect(defaultService.unlocked, isFalse);
    expect(await defaultService.unlockWithOwnerCode('123456'), isTrue);
    expect(defaultService.unlocked, isTrue);
  });

  test('wrong code preserves lock, demo code persists and refreshes widgets',
      () async {
    await premium.initialize();
    expect(widgetUpdates, [false]);
    expect(await premium.unlockWithOwnerCode('000000'), isFalse);
    expect(premium.unlocked, isFalse);
    expect(await premium.unlockWithOwnerCode(_testOwnerCode), isTrue);
    expect(widgetUpdates, [false, true]);

    final restarted = PremiumService(
      purchaseProductId: '',
      publishEntitlement: (unlocked) async => widgetUpdates.add(unlocked),
    );
    addTearDown(restarted.dispose);
    await restarted.initialize();
    expect(restarted.unlocked, isTrue);
    expect(widgetUpdates.last, isTrue);
  });

  test('pending and canceled Play flows stay locked', () async {
    await premium.loadProduct();
    expect(premium.price, billing.product.price);
    await premium.buy();
    expect(billing.launchedPurchase?.productDetails, billing.product);

    await emit(_purchase(PurchaseStatus.pending));
    expect(premium.unlocked, isFalse);
    expect(premium.billingStatus, PremiumBillingStatus.pending);
    await emit(_purchase(PurchaseStatus.canceled));
    expect(premium.billingStatus, PremiumBillingStatus.canceled);
    expect(premium.unlocked, isFalse);
    expect(widgetUpdates, [false]);
    expect(billing.completed, isEmpty);
  });

  test('only the configured purchased product with a token grants access',
      () async {
    await premium.initialize();
    await emit(_purchase(PurchaseStatus.purchased, productId: 'other'));
    await emit(_purchase(PurchaseStatus.purchased, token: ''));
    expect(premium.unlocked, isFalse);
    expect(billing.completed, isEmpty);

    final purchased = _purchase(PurchaseStatus.purchased);
    await emit(purchased);
    expect(premium.unlocked, isTrue);
    expect(premium.permanentlyUnlocked, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('premium_unlocked'), isTrue);
    expect(widgetUpdates, [false, true]);
    expect(billing.completed, [purchased]);
  });

  test('restore grants access only when Play returns the owned product',
      () async {
    await premium.restore();
    expect(premium.unlocked, isFalse);

    billing.restoration = _purchase(
      PurchaseStatus.restored,
      playState: PurchaseStateWrapper.pending,
    );
    await premium.restore();
    expect(premium.billingStatus, PremiumBillingStatus.pending);
    expect(premium.unlocked, isFalse);
    expect(billing.completed, isEmpty);

    billing.restoration = _purchase(PurchaseStatus.restored);
    await premium.restore();
    expect(premium.unlocked, isTrue);
    expect(premium.permanentlyUnlocked, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('premium_unlocked'), isTrue);
    expect(billing.completed, [billing.restoration]);
    expect(widgetUpdates, [false, true]);
  });

  test('async Play load failure clears busy and permits retry', () async {
    billing.queryFails = true;
    await premium.loadProduct();
    expect(premium.busy, isFalse);
    expect(premium.billingStatus, PremiumBillingStatus.failed);
    expect(premium.price, isNull);

    billing.queryFails = false;
    await premium.loadProduct();
    expect(premium.price, billing.product.price);
  });

  test('the development APK uses both sample units and cannot take payments',
      () {
    final units = AdPolicy.resolveAndroidUnits(
      appId: AdPolicy.testAppId,
      bannerId: '',
      rewardedId: '',
      testAds: true,
      release: true,
    );
    expect(units.banner, AdPolicy.testBannerId);
    expect(units.rewarded, AdPolicy.testRewardedId);
    final demo = PremiumService(purchaseProductId: 'premium');
    addTearDown(demo.dispose);
    expect(demo.playConfigured, isFalse);
  });

  test('test and live ad IDs cannot be mixed', () {
    const publisher = 'ca-app-pub-1000000000000000';
    const app = '$publisher~1000000000';
    const banner = '$publisher/2000000000';
    const reward = '$publisher/3000000000';
    const disabled = (banner: null, rewarded: null);
    expect(
        AdPolicy.resolveAndroidUnits(
          appId: app,
          bannerId: banner,
          rewardedId: reward,
          testAds: true,
          release: true,
        ),
        disabled);
    expect(
        AdPolicy.resolveAndroidUnits(
          appId: AdPolicy.testAppId,
          bannerId: AdPolicy.testBannerId,
          rewardedId: AdPolicy.testRewardedId,
          testAds: false,
          release: true,
        ),
        disabled);
    expect(
        AdPolicy.resolveAndroidUnits(
          appId: app,
          bannerId: banner,
          rewardedId: reward,
          testAds: false,
          release: true,
        ),
        (banner: banner, rewarded: reward));
    expect(
        AdPolicy.resolveAndroidUnits(
          appId: app,
          bannerId: banner,
          rewardedId: banner,
          testAds: false,
          release: true,
        ).rewarded,
        isNull);
  });

  test('ads require free browsing and consent', () {
    for (final unlocked in [true, false]) {
      for (final browse in [true, false]) {
        for (final consent in [true, false]) {
          expect(
            AdPolicy.allowBanner(
              premium: unlocked,
              mainNotesBrowse: browse,
              consent: consent,
            ),
            !unlocked && browse && consent,
          );
        }
      }
    }
    expect(AdPolicy.androidBannerId, AdPolicy.testBannerId);
    expect(AdPolicy.androidRewardedId, AdPolicy.testRewardedId);
  });

  test('locked widget route opens Premium and preserves natural note shares',
      () {
    final premium = DeepLinkRoute.parse(Uri.parse('notecaller://premium'));
    final sharedNote =
        DeepLinkRoute.parse(Uri.parse('notecaller://natural_note?text=note'));
    expect(premium.type, DeepLinkRouteType.premium);
    expect(sharedNote.type, DeepLinkRouteType.naturalNote);
    expect(sharedNote.naturalNoteText, 'note');
  });
}
