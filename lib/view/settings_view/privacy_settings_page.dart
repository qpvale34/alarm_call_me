import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../services/privacy_service.dart';
import 'settings_card.dart';

class PrivacySettingsPage extends StatefulWidget {
  const PrivacySettingsPage({
    super.key,
    required this.service,
    this.onWidgetPrivacyChanged,
  });

  final PrivacyService service;
  final Future<void> Function()? onWidgetPrivacyChanged;

  @override
  State<PrivacySettingsPage> createState() => _PrivacySettingsPageState();
}

class _PrivacySettingsPageState extends State<PrivacySettingsPage> {
  bool _busy = false;

  Future<void> _changeLock(bool enabled) async {
    setState(() => _busy = true);
    try {
      final available = await widget.service.availability;
      if (!mounted) return;
      if (!available) {
        _showMessage('privacyAuthenticationUnavailable');
        return;
      }
      final success = await widget.service.setLockEnabled(
        enabled,
        reason: (enabled ? 'privacyEnableReason' : 'privacyDisableReason').tr(),
        cancel: 'privacyCancel'.tr(),
      );
      if (!success && mounted) _showMessage('privacyAuthenticationFailed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeWidgetMode(WidgetPrivacyMode? mode) async {
    if (mode == null || mode == widget.service.widgetMode || _busy) return;
    setState(() => _busy = true);
    try {
      if (await widget.service.setWidgetMode(mode)) {
        await widget.onWidgetPrivacyChanged?.call();
      } else if (mounted) {
        _showMessage('privacyWidgetUpdateFailed');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String key) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(key.tr())),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.service,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: Text('privacy'.tr())),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: SwitchListTile(
                secondary: NeumorphicIconBadge(
                  icon: Icons.lock_outline_rounded,
                  iconColor: Theme.of(context).colorScheme.primary,
                  size: 36,
                  iconSize: 20,
                ),
                title: Text('privacyLock'.tr()),
                subtitle: Text('privacyLockExplanation'.tr()),
                value: widget.service.isEnabled,
                onChanged: _busy ? null : _changeLock,
              ),
            ),
            const SizedBox(height: 16),
            SettingsCard(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Row(
                      children: [
                        NeumorphicIconBadge(
                          icon: Icons.widgets_outlined,
                          iconColor: Theme.of(context).colorScheme.primary,
                          size: 36,
                          iconSize: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'privacyWidget'.tr(),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                      ],
                    ),
                  ),
                  RadioGroup<WidgetPrivacyMode>(
                    groupValue: widget.service.widgetMode,
                    onChanged: _changeWidgetMode,
                    child: Column(
                      children: [
                        for (final mode in WidgetPrivacyMode.values)
                          RadioListTile<WidgetPrivacyMode>(
                            title: Text(switch (mode) {
                              WidgetPrivacyMode.full => 'privacyFull'.tr(),
                              WidgetPrivacyMode.titleOnly =>
                                'privacyTitleOnly'.tr(),
                              WidgetPrivacyMode.hidden => 'privacyHidden'.tr(),
                            }),
                            value: mode,
                            enabled: !_busy,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
