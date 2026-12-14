import 'package:flutter/foundation.dart';

class AdPolicy {
  static const testBannerId = 'ca-app-pub-3940256099942544/9214589741';
  static const testRewardedId = 'ca-app-pub-3940256099942544/5224354917';
  static const _testPublisher = 'ca-app-pub-3940256099942544';
  static const testAppId = '$_testPublisher~3347511713';
  static const _appId = String.fromEnvironment('ADMOB_ANDROID_APP_ID');
  static const _bannerId = String.fromEnvironment('ADMOB_ANDROID_BANNER_ID');
  static const _rewardedId =
      String.fromEnvironment('ADMOB_ANDROID_REWARDED_ID');
  // Keep the existing workflow input compatible with older build scripts.
  static const _testAds = bool.fromEnvironment('ADMOB_ANDROID_TEST_REWARDED');
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static final _units = resolveAndroidUnits(
    appId: kDebugMode ? testAppId : _appId,
    bannerId: _bannerId,
    rewardedId: _rewardedId,
    testAds: kDebugMode || _testAds,
    release: kReleaseMode,
  );

  static String? get androidBannerId => _isAndroid ? _units.banner : null;
  static String? get androidRewardedId => _isAndroid ? _units.rewarded : null;
  static bool get usingTestAds => androidRewardedId == testRewardedId;

  static bool get adsConfigured =>
      androidBannerId != null || androidRewardedId != null;

  @visibleForTesting
  static ({String? banner, String? rewarded}) resolveAndroidUnits({
    required String appId,
    required String bannerId,
    required String rewardedId,
    required bool testAds,
    required bool release,
  }) {
    const disabled = (banner: null, rewarded: null);
    if (testAds) {
      return appId == testAppId
          ? (banner: testBannerId, rewarded: testRewardedId)
          : disabled;
    }
    if (!release ||
        appId.startsWith(_testPublisher) ||
        !RegExp(r'^ca-app-pub-[0-9]{16}~[0-9]{10}$').hasMatch(appId)) {
      return disabled;
    }
    final publisher = appId.split('~').first;
    String? validate(String id) => id.startsWith('$publisher/') &&
            RegExp(r'^ca-app-pub-[0-9]{16}/[0-9]{10}$').hasMatch(id)
        ? id
        : null;
    return (
      banner: validate(bannerId),
      rewarded: bannerId == rewardedId ? null : validate(rewardedId),
    );
  }

  static bool allowBanner({
    required bool premium,
    required bool mainNotesBrowse,
    required bool consent,
  }) =>
      !premium && mainNotesBrowse && consent;
}
