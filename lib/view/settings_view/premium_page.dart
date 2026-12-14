import 'dart:async';

import 'package:clock_analog/services/ad_consent_service.dart';
import 'package:clock_analog/services/ad_policy.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_badge.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/settings_view/premium_unlock_celebration.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class PremiumPage extends StatefulWidget {
  const PremiumPage({super.key, this.service});

  final PremiumService? service;

  static Future<void>? _openRoute;

  static Future<void> open(NavigatorState navigator,
      {PremiumService? service}) {
    return _openRoute ??= navigator
        .push(MaterialPageRoute<void>(
            builder: (_) => PremiumPage(service: service)))
        .whenComplete(() => _openRoute = null);
  }

  @override
  State<PremiumPage> createState() => _PremiumPageState();
}

class _PremiumPageState extends State<PremiumPage> {
  late final PremiumService _premium;
  final _consent = AdConsentService.instance;
  final _code = TextEditingController();
  bool _submittingCode = false;
  bool _openingPrivacyOptions = false;
  bool _entitlementBaselineSet = false;
  bool _wasUnlocked = false;
  bool _celebrationOpen = false;
  String? _codeError;
  String? _rewardMessage;

  @override
  void initState() {
    super.initState();
    _premium = widget.service ?? PremiumService.instance;
    _premium.addListener(_onPremiumChanged);
    _onPremiumChanged();
    unawaited(_premium.playConfigured
        ? _premium.loadProduct()
        : _premium.initialize());
    unawaited(_consent.refreshPrivacyOptions());
  }

  @override
  void dispose() {
    _premium.removeListener(_onPremiumChanged);
    _code.dispose();
    super.dispose();
  }

  Future<void> _submitCode() async {
    if (_submittingCode) return;
    setState(() {
      _submittingCode = true;
      _codeError = null;
    });
    String? error;
    try {
      if (!await _premium.unlockWithOwnerCode(_code.text)) {
        error = 'premium.invalidCode';
      }
    } catch (_) {
      error = 'premium.codeFailed';
    }
    if (!mounted) return;
    setState(() {
      _submittingCode = false;
      _codeError = error;
    });
  }

  Future<void> _openPrivacyOptions() async {
    setState(() => _openingPrivacyOptions = true);
    final opened = await _consent.showPrivacyOptions();
    if (!mounted) return;
    setState(() => _openingPrivacyOptions = false);
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('premium.privacyFailed'.tr())),
      );
    }
  }

  Future<void> _watchRewardAd() async {
    setState(() => _rewardMessage = null);
    final status = await _premium.watchRewardAd(
      canShow: () =>
          mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          ModalRoute.of(context)?.isCurrent == true,
    );
    if (!mounted) return;
    setState(() {
      _rewardMessage = switch (status) {
        PremiumRewardStatus.unavailable => 'premium.rewardUnavailable',
        PremiumRewardStatus.dismissed => 'premium.rewardDismissed',
        PremiumRewardStatus.failed => 'premium.rewardFailed',
        PremiumRewardStatus.granted || PremiumRewardStatus.ignored => null,
      };
    });
  }

  void _onPremiumChanged() {
    if (!_premium.ready || _premium.rewardAdBusy) return;
    if (!_entitlementBaselineSet) {
      _entitlementBaselineSet = true;
      _wasUnlocked = _premium.unlocked;
      return;
    }
    if (_wasUnlocked || !_premium.unlocked) {
      _wasUnlocked = _premium.unlocked;
      return;
    }
    _wasUnlocked = true;
    if (_celebrationOpen) return;
    _celebrationOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        _celebrationOpen = false;
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (_) => const PremiumUnlockCelebration(),
      );
      if (mounted) _celebrationOpen = false;
    });
  }

  Widget _card(Widget child) => Neumorphic(
        padding: const EdgeInsets.all(16),
        style: NeumorphicStyle(
          color: Theme.of(context).scaffoldBackgroundColor,
          intensity: 0.65,
          depth: 4,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(18)),
        ),
        child: child,
      );

  Widget _featureCard({
    required Key key,
    required Widget leading,
    required Widget title,
    Widget? subtitle,
    Widget? trailing,
    EdgeInsets? contentPadding,
  }) {
    return KeyedSubtree(
      key: key,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: _card(
          ListTile(
            contentPadding: contentPadding,
            leading: leading,
            title: title,
            subtitle: subtitle,
            trailing: trailing,
          ),
        ),
      ),
    );
  }

  Widget _action(String label, VoidCallback? onPressed,
      {bool primary = false}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = onPressed != null;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: NeumorphicButton(
        onPressed: onPressed,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        style: NeumorphicStyle(
          color: primary && enabled
              ? colors.primary
              : theme.scaffoldBackgroundColor,
          depth: enabled ? 3 : 0,
          intensity: 0.6,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelLarge?.copyWith(
            color: !enabled
                ? theme.disabledColor
                : primary
                    ? colors.onPrimary
                    : colors.onSurface,
          ),
        ),
      ),
    );
  }

  String? get _billingMessage => switch (_premium.billingStatus) {
        PremiumBillingStatus.idle => null,
        PremiumBillingStatus.pending => 'premium.pending',
        PremiumBillingStatus.canceled => 'premium.canceled',
        PremiumBillingStatus.failed => 'premium.playFailed',
        PremiumBillingStatus.restoreRequested => 'premium.restoreRequested',
      };

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text('premium.title'.tr())),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([_premium, _consent]),
          builder: (context, _) {
            final price = _premium.price;
            final billingMessage = _billingMessage;
            final rewardExpiry = _premium.rewardExpiry;
            final temporary =
                !_premium.permanentlyUnlocked && rewardExpiry != null;
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                if (_premium.unlocked) ...[
                  _card(
                    Column(
                      key: const Key('premium_active_status'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            NeumorphicIconBadge(
                              icon: Icons.verified_rounded,
                              iconColor: primary,
                              size: 44,
                              iconSize: 26,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'premium.activeStatusTitle'.tr(),
                                    style: theme.titleMedium
                                        ?.copyWith(color: primary),
                                  ),
                                  Text('premium.active'.tr()),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(temporary
                            ? 'premium.rewardActive'.tr(args: [
                                DateFormat.yMMMd(
                                  Localizations.localeOf(context).toString(),
                                ).add_jm().format(rewardExpiry.toLocal()),
                              ])
                            : 'premium.activeStatusMessage'.tr()),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                if (_premium.ready &&
                    !_premium.unlocked &&
                    _premium.rewardAdAvailable) ...[
                  _card(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('premium.rewardDescription'.tr()),
                        const SizedBox(height: 8),
                        _action(
                          'premium.rewardAction'.tr(),
                          _premium.rewardAdBusy || _openingPrivacyOptions
                              ? null
                              : _watchRewardAd,
                          primary: true,
                        ),
                        if (_premium.rewardAdBusy)
                          const LinearProgressIndicator(),
                        if (AdPolicy.usingTestAds)
                          Text(
                            'premium.testAdDescription'.tr(),
                            textAlign: TextAlign.center,
                            style: theme.bodySmall,
                          ),
                        if (_rewardMessage case final message?)
                          Semantics(
                            liveRegion: true,
                            child: Text(message.tr()),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_premium.ready &&
                        !_premium.permanentlyUnlocked &&
                        !_premium.playConfigured)
                      _featureCard(
                        key: const Key('premium_play_placeholder'),
                        contentPadding: EdgeInsets.zero,
                        leading: NeumorphicIconBadge(
                          icon: Icons.shop_outlined,
                          iconColor: primary,
                          size: 40,
                          iconSize: 22,
                        ),
                        title: Text('premium.playPlaceholderTitle'.tr()),
                        subtitle: Text('premium.playComingSoon'.tr()),
                      ),
                    _featureCard(
                      key: const Key('premium_feature_notesWidget'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.widgets_outlined,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.notesWidget'.tr()),
                      subtitle: Text('premium.notesWidgetDescription'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    _featureCard(
                      key: const Key('premium_feature_quickWidget'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.edit_note_rounded,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.quickWidget'.tr()),
                      subtitle: Text('premium.quickWidgetDescription'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    _featureCard(
                      key: const Key('premium_feature_noAds'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.block_outlined,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.noAds'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    _featureCard(
                      key: const Key('premium_feature_selectedText'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.text_snippet_outlined,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.selectedText'.tr()),
                      subtitle: Text('premium.selectedTextDescription'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    _featureCard(
                      key: const Key('premium_feature_shareContent'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.share_outlined,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.shareContent'.tr()),
                      subtitle: Text('premium.shareContentDescription'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    _featureCard(
                      key: const Key('premium_feature_noteTools'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.auto_awesome_rounded,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.noteTools'.tr()),
                      subtitle: Text('premium.noteToolsDescription'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    _featureCard(
                      key: const Key('premium_feature_backupAndImport'),
                      contentPadding: EdgeInsets.zero,
                      leading: NeumorphicIconBadge(
                        icon: Icons.backup_outlined,
                        iconColor: primary,
                        size: 40,
                        iconSize: 22,
                      ),
                      title: Text('premium.backupAndImport'.tr()),
                      subtitle: Text('premium.backupAndImportDescription'.tr()),
                      trailing: _premium.unlocked
                          ? null
                          : PremiumBadge(service: _premium),
                    ),
                    const SizedBox(height: 12),
                  ],
                ),
                if (!_premium.ready) ...[
                  const SizedBox(height: 20),
                  const Center(child: CircularProgressIndicator()),
                ] else if (!_premium.permanentlyUnlocked) ...[
                  if (_premium.playConfigured) ...[
                    const SizedBox(height: 16),
                    _card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('premium.oneTime'.tr(),
                              style: theme.titleMedium),
                          const SizedBox(height: 8),
                          if (_premium.busy) const LinearProgressIndicator(),
                          if (price != null)
                            _action(
                              'premium.buy'.tr(args: [price]),
                              _premium.busy ||
                                      _premium.billingStatus ==
                                          PremiumBillingStatus.pending
                                  ? null
                                  : _premium.buy,
                              primary: true,
                            )
                          else if (!_premium.busy &&
                              _premium.billingStatus !=
                                  PremiumBillingStatus.pending)
                            _action(
                                'premium.retryPlay'.tr(), _premium.loadProduct),
                          TextButton(
                            onPressed: _premium.busy ? null : _premium.restore,
                            child: Text('premium.restore'.tr()),
                          ),
                          if (billingMessage != null)
                            Semantics(
                              liveRegion: true,
                              child: Text(billingMessage.tr()),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (_premium.ownerCodeAvailable) ...[
                    const SizedBox(height: 16),
                    _card(
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            controller: _code,
                            obscureText: true,
                            autocorrect: false,
                            enableSuggestions: false,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submitCode(),
                            decoration: InputDecoration(
                              labelText: 'premium.ownerCode'.tr(),
                              errorText: _codeError?.tr(),
                            ),
                          ),
                          const SizedBox(height: 8),
                          _action(
                            'premium.applyCode'.tr(),
                            _submittingCode ? null : _submitCode,
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
                if (_consent.privacyOptionsRequired) ...[
                  const SizedBox(height: 16),
                  _action(
                    'premium.adPrivacy'.tr(),
                    _openingPrivacyOptions || _premium.rewardAdBusy
                        ? null
                        : _openPrivacyOptions,
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
