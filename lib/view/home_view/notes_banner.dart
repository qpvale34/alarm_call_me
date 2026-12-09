import 'dart:async';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/ad_consent_service.dart';
import 'package:clock_analog/services/ad_policy.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class NotesBanner extends StatelessWidget {
  const NotesBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final id = AdPolicy.androidBannerId;
    if (id == null || ModalRoute.isCurrentOf(context) != true) {
      return const SizedBox.shrink();
    }
    final premium = PremiumService.instance;
    return ListenableBuilder(
      listenable: premium,
      builder: (_, __) {
        if (!premium.ready || premium.unlocked) return const SizedBox.shrink();
        return LayoutBuilder(
          builder: (_, constraints) {
            if (constraints.maxWidth < AdSize.banner.width) {
              return const SizedBox.shrink();
            }
            return _BannerSlot(id: id);
          },
        );
      },
    );
  }
}

class _BannerSlot extends StatefulWidget {
  const _BannerSlot({required this.id});

  final String id;

  @override
  State<_BannerSlot> createState() => _BannerSlotState();
}

class _BannerSlotState extends State<_BannerSlot> {
  final _consent = AdConsentService.instance;
  BannerAd? _ad;
  bool _loaded = false;
  bool _loading = false;
  bool _attempted = false;

  @override
  void initState() {
    super.initState();
    _consent.addListener(_onConsentChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _consent.requestConsent();
      if (mounted) _onConsentChanged();
    });
  }

  void _onConsentChanged() {
    if (!AdPolicy.allowBanner(
      premium: PremiumService.instance.unlocked,
      mainNotesBrowse: true,
      consent: _consent.canRequestAds,
    )) {
      _attempted = false;
      _removeAd();
      return;
    }
    if (!_attempted && !_loading) unawaited(_load());
  }

  Future<void> _load() async {
    _loading = true;
    _attempted = true;
    try {
      await _consent.initializeAds();
      if (!mounted ||
          !_consent.canRequestAds ||
          PremiumService.instance.unlocked) {
        return;
      }
      final ad = BannerAd(
        size: AdSize.banner,
        adUnitId: widget.id,
        request: const AdRequest(),
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (mounted && identical(ad, _ad)) {
              setState(() => _loaded = true);
            }
          },
          onAdFailedToLoad: (ad, error) {
            if (identical(ad, _ad)) _removeAd();
          },
        ),
      );
      _ad = ad;
      await ad.load();
    } catch (error, stackTrace) {
      _removeAd();
      AppLogger.error('Notes banner failed', error, stackTrace);
    } finally {
      _loading = false;
    }
  }

  void _removeAd() {
    final previous = _ad;
    _ad = null;
    if (previous == null) return;
    if (mounted && _loaded) {
      // Unmount the platform view before disposing its ad.
      setState(() => _loaded = false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(previous.dispose());
      });
    } else {
      unawaited(previous.dispose());
    }
  }

  @override
  Widget build(BuildContext context) {
    final ad = _ad;
    if (!_loaded || ad == null) return const SizedBox.shrink();
    return SafeArea(
      top: false,
      bottom: false,
      child: Center(
        child: SizedBox(
          width: ad.size.width.toDouble(),
          height: ad.size.height.toDouble(),
          child: AdWidget(ad: ad),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _consent.removeListener(_onConsentChanged);
    final ad = _ad;
    if (ad != null) unawaited(ad.dispose());
    super.dispose();
  }
}
