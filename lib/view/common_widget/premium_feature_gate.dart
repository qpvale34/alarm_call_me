import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Waits for the upgrade route to close, then checks the actual entitlement.
final _prompting = <NavigatorState>{};

Future<bool> ensurePremiumAccess(NavigatorState navigator,
    {PremiumService? service}) async {
  final premium = service ?? PremiumService.instance;
  if (!premium.ready) await premium.initialize();
  if (!navigator.mounted) return false;
  if (premium.unlocked) return true;
  final overlay = navigator.overlay;
  if (overlay == null || !_prompting.add(navigator)) return false;
  try {
    FocusManager.instance.primaryFocus?.unfocus();
    final upgrade = await showDialog<bool>(
      context: overlay.context,
      useRootNavigator: false,
      builder: (context) => AlertDialog(
        key: const Key('premium-reward-dialog'),
        title: Text('premium.title'.tr()),
        content: Text('premium.required'.tr()),
        actions: [
          TextButton(
            key: const Key('premium-reward-decline'),
            onPressed: () => Navigator.pop(context, false),
            child: Text('premium.rewardDecline'.tr()),
          ),
          FilledButton(
            key: const Key('premium-open-options'),
            onPressed: () => Navigator.pop(context, true),
            child: Text('premium.options'.tr()),
          ),
        ],
      ),
    );
    if (upgrade == true && navigator.mounted && !premium.unlocked) {
      await PremiumPage.open(navigator, service: premium);
    }
  } finally {
    _prompting.remove(navigator);
  }
  return navigator.mounted && premium.unlocked;
}

/// Does not create its child (or start parsing) until access is granted.
class PremiumFeatureGate extends StatefulWidget {
  const PremiumFeatureGate({super.key, required this.builder, this.service});
  final WidgetBuilder builder;
  final PremiumService? service;

  @override
  State<PremiumFeatureGate> createState() => _PremiumFeatureGateState();
}

class _PremiumFeatureGateState extends State<PremiumFeatureGate> {
  bool _allowed = false;
  bool _checking = false;

  PremiumService get _premium => widget.service ?? PremiumService.instance;

  @override
  void initState() {
    super.initState();
    _allowed = _premium.ready && _premium.unlocked;
    if (!_allowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    if (!mounted || _checking) return;
    _checking = true;
    final allowed =
        await ensurePremiumAccess(Navigator.of(context), service: _premium);
    if (!mounted) return;
    _checking = false;
    if (allowed) {
      setState(() => _allowed = true);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _premium,
        builder: (context, _) {
          if (!_allowed) return const SizedBox.shrink();
          if (_premium.unlocked) return widget.builder(context);
          return Scaffold(
            appBar: AppBar(),
            body: Center(
              child: FilledButton(
                onPressed: _check,
                child: Text('premium.title'.tr()),
              ),
            ),
          );
        },
      );
}
