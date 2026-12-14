import 'dart:async';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/ad_consent_service.dart';
import 'package:clock_analog/services/ad_policy.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

class NotesBanner extends StatelessWidget {
  const NotesBanner({super.key, this.service, this.consent});

  final PremiumService? service;
  final AdConsentService? consent;

  @override
  Widget build(BuildContext context) => MediaQuery.fromView(
        // Scaffold consumes the keyboard inset when resizing its body.
        view: View.of(context),
        child: Builder(builder: _buildBanner),
      );

  Widget _buildBanner(BuildContext context) {
    final id = AdPolicy.androidBannerId;
    if (id == null ||
        ModalRoute.isCurrentOf(context) != true ||
        MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final premium = service ?? PremiumService.instance;
    return ListenableBuilder(
      listenable: premium,
      builder: (_, __) {
        if (!premium.ready || premium.unlocked) return const SizedBox.shrink();
        return SafeArea(
          top: false,
          bottom: false,
          child: LayoutBuilder(
            builder: (_, constraints) {
              if (!constraints.hasBoundedWidth) return const SizedBox.shrink();
              final width = constraints.maxWidth.floor();
              if (width < AdSize.banner.width) return const SizedBox.shrink();
              return _BannerSlot(
                key: ValueKey((width, premium, consent)),
                id: id,
                width: width,
                premium: premium,
                consent: consent ?? AdConsentService.instance,
              );
            },
          ),
        );
      },
    );
  }
}

class _BannerSlot extends StatefulWidget {
  const _BannerSlot({
    super.key,
    required this.id,
    required this.width,
    required this.premium,
    required this.consent,
  });

  final String id;
  final int width;
  final PremiumService premium;
  final AdConsentService consent;

  @override
  State<_BannerSlot> createState() => _BannerSlotState();
}

class _BannerSlotState extends State<_BannerSlot> {
  AdConsentService get _consent => widget.consent;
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
      premium: widget.premium.unlocked,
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
      if (!mounted || !_consent.canRequestAds || widget.premium.unlocked) {
        return;
      }
      final size =
          await AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(
        widget.width,
      );
      if (!mounted || !_consent.canRequestAds || widget.premium.unlocked) {
        return;
      }
      final ad = BannerAd(
        size: size ?? AdSize.banner,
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
    final Widget content;
    if (_loaded && ad != null) {
      content = SizedBox(
        width: ad.size.width.toDouble(),
        height: ad.size.height.toDouble(),
        child: AdWidget(ad: ad),
      );
    } else if (widget.id == AdPolicy.testBannerId) {
      // Local, non-clickable preview only. Never request an ad before consent.
      final colors = Theme.of(context).colorScheme;
      content = Container(
        key: const Key('notes_test_banner'),
        alignment: Alignment.center,
        height: AdSize.banner.height.toDouble(),
        color: colors.surfaceContainerLow,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.ad_units_outlined,
                size: 18, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Text('premium.testAdLabel'.tr(),
                style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
      );
    } else {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      child: Center(child: content),
    );
  }

  @override
  void dispose() {
    _consent.removeListener(_onConsentChanged);
    final ad = _ad;
    _ad = null;
    if (ad != null) unawaited(ad.dispose());
    super.dispose();
  }
}
