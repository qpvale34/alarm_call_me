import 'package:flutter/foundation.dart';

class AdPolicy {
  static const testBannerId = 'ca-app-pub-3940256099942544/9214589741';
  static const testRewardedId = 'ca-app-pub-3940256099942544/5224354917';
  static const _testAppId = 'ca-app-pub-3940256099942544';
  static const _appId = String.fromEnvironment('ADMOB_ANDROID_APP_ID');
  static const _bannerId = String.fromEnvironment('ADMOB_ANDROID_BANNER_ID');
  static const _rewardedId =
      String.fromEnvironment('ADMOB_ANDROID_REWARDED_ID');
  static const _testRewarded =
      bool.fromEnvironment('ADMOB_ANDROID_TEST_REWARDED');
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static String? get androidBannerId => _androidUnitId(_bannerId, testBannerId);

  static String? get androidRewardedId {
    if (!_isAndroid) return null;
    if (kDebugMode) return testRewardedId;
    if (_testRewarded) {
      return _appId == '$_testAppId~3347511713' ? testRewardedId : null;
    }
    if (_rewardedId == _bannerId) return null;
    return _androidUnitId(_rewardedId, testRewardedId);
  }

  static bool get adsConfigured =>
      androidBannerId != null || androidRewardedId != null;

  static String? _androidUnitId(String unitId, String testUnitId) {
    if (!_isAndroid) return null;
    if (kDebugMode) return testUnitId;
    if (!kReleaseMode) return null;
    if (!RegExp(r'^ca-app-pub-[0-9]{16}~[0-9]{10}$').hasMatch(_appId) ||
        !RegExp(r'^ca-app-pub-[0-9]{16}/[0-9]{10}$').hasMatch(unitId) ||
        _appId.startsWith(_testAppId) ||
        unitId.startsWith(_testAppId) ||
        _appId.split('~').first != unitId.split('/').first) {
      return null;
    }
    return unitId;
  }

  static bool allowBanner({
    required bool premium,
    required bool mainNotesBrowse,
    required bool consent,
  }) =>
      !premium && mainNotesBrowse && consent;
}
