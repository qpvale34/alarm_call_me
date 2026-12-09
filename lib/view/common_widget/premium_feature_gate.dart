import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:flutter/material.dart';

/// Waits for the upgrade route to close, then checks the actual entitlement.
Future<bool> ensurePremiumAccess(NavigatorState navigator,
    {PremiumService? service}) async {
  final premium = service ?? PremiumService.instance;
  if (!premium.ready) await premium.initialize();
  if (!navigator.mounted) return false;
  if (!premium.unlocked) await PremiumPage.open(navigator, service: premium);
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

  @override
  void initState() {
    super.initState();
    final premium = widget.service ?? PremiumService.instance;
    _allowed = premium.ready && premium.unlocked;
    if (!_allowed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    if (!mounted) return;
    final allowed = await ensurePremiumAccess(Navigator.of(context),
        service: widget.service);
    if (!mounted) return;
    if (allowed) {
      setState(() => _allowed = true);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) =>
      _allowed ? widget.builder(context) : const SizedBox.shrink();
}
