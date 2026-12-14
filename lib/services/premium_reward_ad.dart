import 'dart:async';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/ad_consent_service.dart';
import 'package:clock_analog/services/ad_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

enum PremiumRewardAdResult { unavailable, dismissed }

class PremiumRewardAd {
  const PremiumRewardAd();

  bool get available => AdPolicy.androidRewardedId != null;

  Future<PremiumRewardAdResult> show({
    required VoidCallback onEarned,
    required bool Function() canShow,
  }) async {
    final unitId = AdPolicy.androidRewardedId;
    if (unitId == null || !canShow()) return PremiumRewardAdResult.unavailable;

    final consent = AdConsentService.instance;
    RewardedAd? ad;
    try {
      await consent.requestConsent();
      if (!consent.canRequestAds || !canShow()) {
        return PremiumRewardAdResult.unavailable;
      }
      await consent.initializeAds();
      if (!consent.canRequestAds) return PremiumRewardAdResult.unavailable;
      ad = await _load(unitId);
      if (ad == null || !consent.canRequestAds || !canShow()) {
        return PremiumRewardAdResult.unavailable;
      }

      final result = Completer<PremiumRewardAdResult>();
      ad.fullScreenContentCallback = FullScreenContentCallback(
        onAdDismissedFullScreenContent: (_) {
          result.complete(PremiumRewardAdResult.dismissed);
        },
        onAdFailedToShowFullScreenContent: (_, error) {
          AppLogger.log('Premium rewarded ad show failed: $error');
          result.complete(PremiumRewardAdResult.unavailable);
        },
      );
      await ad.show(onUserEarnedReward: (_, __) => onEarned());
      return await result.future;
    } catch (error, stackTrace) {
      AppLogger.error('Premium rewarded ad failed', error, stackTrace);
      return PremiumRewardAdResult.unavailable;
    } finally {
      await ad?.dispose();
    }
  }

  Future<RewardedAd?> _load(String unitId) async {
    final result = Completer<RewardedAd?>();
    final timer = Timer(const Duration(seconds: 15), () {
      if (!result.isCompleted) result.complete(null);
    });
    unawaited(RewardedAd.load(
      adUnitId: unitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          if (result.isCompleted) {
            unawaited(ad.dispose());
          } else {
            result.complete(ad);
          }
        },
        onAdFailedToLoad: (error) {
          AppLogger.log('Premium rewarded ad load failed: $error');
          if (!result.isCompleted) result.complete(null);
        },
      ),
    ).catchError((Object error, StackTrace stackTrace) {
      AppLogger.error(
          'Could not request Premium rewarded ad', error, stackTrace);
      if (!result.isCompleted) result.complete(null);
    }));
    try {
      return await result.future;
    } finally {
      timer.cancel();
    }
  }
}
