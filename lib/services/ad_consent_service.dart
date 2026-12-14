import 'dart:async';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/ad_policy.dart';
import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class AdConsentService extends ChangeNotifier {
  AdConsentService._();

  static final instance = AdConsentService._();

  Future<bool>? _consentRequest;
  Future<InitializationStatus>? _mobileAdsInitialization;
  bool _canRequestAds = false;
  bool _privacyOptionsRequired = false;

  bool get canRequestAds => _canRequestAds;
  bool get privacyOptionsRequired => _privacyOptionsRequired;

  Future<void> requestConsent() async {
    if (!AdPolicy.adsConfigured) return;
    final request = _consentRequest ??= _requestConsent();
    if (!await request && identical(_consentRequest, request)) {
      _consentRequest = null;
    }
  }

  Future<bool> _requestConsent() async {
    try {
      final updated = Completer<bool>();
      ConsentInformation.instance.requestConsentInfoUpdate(
        ConsentRequestParameters(),
        () => updated.complete(true),
        (error) {
          AppLogger.log('Ad consent update failed: ${error.message}');
          updated.complete(false);
        },
      );
      var succeeded = await updated.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => false,
      );
      if (succeeded) {
        await ConsentForm.loadAndShowConsentFormIfRequired((error) {
          if (error != null) {
            AppLogger.log('Ad consent form failed: ${error.message}');
            succeeded = false;
          }
        });
      }
      await _readConsent();
      return succeeded;
    } catch (error, stackTrace) {
      AppLogger.error('Ad consent failed', error, stackTrace);
      return false;
    }
  }

  Future<void> refreshPrivacyOptions() async {
    if (!AdPolicy.adsConfigured) return;
    try {
      await _readPrivacyOptions();
      notifyListeners();
    } catch (error, stackTrace) {
      AppLogger.error('Ad privacy options unavailable', error, stackTrace);
    }
  }

  Future<bool> showPrivacyOptions() async {
    if (!_privacyOptionsRequired) return false;
    // Remove the banner while the native options form is on top.
    _canRequestAds = false;
    notifyListeners();
    try {
      final result = Completer<bool>();
      await ConsentForm.showPrivacyOptionsForm((error) {
        result.complete(error == null);
      });
      final succeeded = await result.future;
      await _readConsent();
      return succeeded;
    } catch (error, stackTrace) {
      AppLogger.error('Could not open ad privacy options', error, stackTrace);
      return false;
    }
  }

  Future<void> _readConsent() async {
    await _readPrivacyOptions();
    _canRequestAds = await ConsentInformation.instance.canRequestAds();
    notifyListeners();
  }

  Future<void> _readPrivacyOptions() async {
    final status =
        await ConsentInformation.instance.getPrivacyOptionsRequirementStatus();
    _privacyOptionsRequired =
        status == PrivacyOptionsRequirementStatus.required;
  }

  Future<void> initializeAds() async {
    final initialization = _mobileAdsInitialization ??=
        MobileAds.instance.initialize().timeout(const Duration(seconds: 15));
    try {
      await initialization;
    } catch (_) {
      if (identical(_mobileAdsInitialization, initialization)) {
        _mobileAdsInitialization = null;
      }
      rethrow;
    }
  }
}
