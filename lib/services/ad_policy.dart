import 'package:flutter/foundation.dart';

class AdPolicy {
  static const testBannerId = 'ca-app-pub-3940256099942544/9214589741';
  static const _testAppId = 'ca-app-pub-3940256099942544';
  static const _appId = String.fromEnvironment('ADMOB_ANDROID_APP_ID');
  static const _bannerId = String.fromEnvironment('ADMOB_ANDROID_BANNER_ID');

  static String? get androidBannerId {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    if (kDebugMode) return testBannerId;
    if (!kReleaseMode) return null;
    if (!RegExp(r'^ca-app-pub-[0-9]{16}~[0-9]{10}$').hasMatch(_appId) ||
        !RegExp(r'^ca-app-pub-[0-9]{16}/[0-9]{10}$').hasMatch(_bannerId) ||
        _appId.startsWith(_testAppId) ||
        _bannerId.startsWith(_testAppId) ||
        _appId.split('~').first != _bannerId.split('/').first) {
      return null;
    }
    return _bannerId;
  }

  static bool allowBanner({
    required bool premium,
    required bool mainNotesBrowse,
    required bool consent,
  }) =>
      !premium && mainNotesBrowse && consent;
}
