import 'dart:async';

import 'package:clock_analog/services/notification_settings_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/settings_view/settings_card.dart';
import 'package:flutter/widget_previews.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

String _t(String key, String fallback) =>
    trOrFallback('notificationSettings.$key', fallback);

String get _sampleTitle => _t('sampleTitle', 'Reminder: Water the plants');
String get _sampleBody => _t('sampleBody', 'Water the plants on the balcony.');

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> {
  final _service = NotificationSettingsService();
  bool _pickingSound = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await _service.load();
    } catch (_) {
      _preferencesError();
    }
  }

  Future<void> _update(
    NotificationPreferences Function(NotificationPreferences) change,
  ) async {
    try {
      await _service.update(change);
    } catch (_) {
      _preferencesError();
    }
  }

  void _preferencesError() =>
      _message(_t('preferencesError', 'Could not save notification settings.'));

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _pickSound() async {
    if (_pickingSound) return;
    setState(() => _pickingSound = true);
    try {
      final result = await _service.pickSound();
      switch (result) {
        case NotificationSoundPickResult.selected:
          _message(_t('soundSelected', 'Notification sound updated.'));
        case NotificationSoundPickResult.unavailable:
          _message(_t('actionUnavailable', 'This action is unavailable.'));
        case NotificationSoundPickResult.cancelled:
          break;
      }
    } catch (_) {
      _preferencesError();
    } finally {
      if (mounted) setState(() => _pickingSound = false);
    }
  }

  Future<void> _sendTest() async {
    final sent = await _service.preview(title: _sampleTitle, body: _sampleBody);
    _message(switch (sent) {
      true => _t('testSent', 'Test notification sent.'),
      false => _t(
          'testUnavailable',
          'Test notification unavailable. Check Android notification settings.',
        ),
      null => _t('actionUnavailable', 'This action is unavailable.'),
    });
  }

  Future<void> _openSystemSettings() async {
    if (!await _service.openSystemSettings()) {
      _message(_t('actionUnavailable', 'This action is unavailable.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_t('title', 'Notifications')),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: NeumorphicIconButton(
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            icon: Icons.arrow_back_ios_new_rounded,
            iconSize: 20,
            onPressed: () => Navigator.pop(context),
          ),
        ),
      ),
      body: SafeArea(
        child: ValueListenableBuilder<NotificationPreferences>(
          valueListenable: _service.notifier,
          builder: (context, preferences, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            children: [
              _NotificationSettingsSection(
                icon: Icons.music_note_rounded,
                title: _t('sound', 'Sound'),
                children: [
                  _toggle(
                    'notification_sound_switch',
                    _t('soundEnabled', 'Notification sound'),
                    preferences.soundEnabled,
                    (current, value) => current.copyWith(soundEnabled: value),
                  ),
                  Text(
                    preferences.soundUri == null
                        ? _t('defaultSound', 'System default')
                        : preferences.soundName ??
                            _t('customSound', 'Custom sound'),
                  ),
                  const SizedBox(height: 8),
                  _action(
                    'notification_pick_sound',
                    _t('chooseSound', 'Choose sound'),
                    icon: Icons.library_music_outlined,
                    onPressed: preferences.soundEnabled && !_pickingSound
                        ? _pickSound
                        : null,
                  ),
                  if (preferences.soundUri != null) ...[
                    const SizedBox(height: 8),
                    _action(
                      'notification_reset_sound',
                      _t('resetSound', 'Use system default'),
                      icon: Icons.restart_alt_rounded,
                      onPressed: _pickingSound
                          ? null
                          : () => _update(
                                (current) => current.copyWith(clearSound: true),
                              ),
                    ),
                  ],
                ],
              ),
              _NotificationSettingsSection(
                icon: Icons.vibration_rounded,
                title: _t('vibration', 'Vibration'),
                children: [
                  _toggle(
                    'notification_vibration_switch',
                    _t('vibrationEnabled', 'Vibrate'),
                    preferences.vibrationEnabled,
                    (current, value) =>
                        current.copyWith(vibrationEnabled: value),
                  ),
                ],
              ),
              _NotificationSettingsSection(
                icon: Icons.notifications_rounded,
                title: _t('presentation', 'Appearance'),
                children: [
                  _toggle(
                    'notification_title_switch',
                    _t('showTitle', 'Show note title'),
                    preferences.showTitle,
                    (current, value) => current.copyWith(showTitle: value),
                  ),
                  _toggle(
                    'notification_content_switch',
                    _t('showContent', 'Show note content'),
                    preferences.showContent,
                    (current, value) => current.copyWith(showContent: value),
                  ),
                  _toggle(
                    'notification_heads_up_switch',
                    _t('headsUp', 'Pop-up notifications'),
                    preferences.headsUp,
                    (current, value) => current.copyWith(headsUp: value),
                  ),
                  _toggle(
                    'notification_badge_switch',
                    _t('badge', 'Notification badge'),
                    preferences.badge,
                    (current, value) => current.copyWith(badge: value),
                  ),
                ],
              ),
              _NotificationSettingsSection(
                icon: Icons.lock_outline_rounded,
                title: _t('privacy', 'Privacy'),
                children: [
                  _toggle(
                    'notification_lockscreen_switch',
                    _t('lockScreenContent', 'Show content on lock screen'),
                    preferences.lockScreenContent,
                    (current, value) =>
                        current.copyWith(lockScreenContent: value),
                  ),
                ],
              ),
              _NotificationSettingsSection(
                icon: Icons.preview_outlined,
                title: _t('preview', 'Preview'),
                children: [
                  _NotificationPreview(preferences: preferences),
                  const SizedBox(height: 8),
                  _action(
                    'notification_test_button',
                    _t('test', 'Send test notification'),
                    icon: Icons.notifications_active_outlined,
                    onPressed: _pickingSound ? null : _sendTest,
                  ),
                  const SizedBox(height: 8),
                  _action(
                    'notification_system_settings',
                    _t('systemSettings', 'Android notification settings'),
                    icon: Icons.settings_outlined,
                    onPressed: _pickingSound ? null : _openSystemSettings,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _t(
                      'channelHelp',
                      'Android settings can override sound and pop-up behavior. Notification volume is controlled by Android.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _action(
    String key,
    String label, {
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    final theme = Theme.of(context);
    final enabled = onPressed != null;
    final color = enabled ? theme.colorScheme.primary : theme.disabledColor;
    return Semantics(
      button: true,
      enabled: enabled,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: NeumorphicButton(
          key: Key(key),
          onPressed: onPressed,
          style: NeumorphicStyle(
            color: theme.scaffoldBackgroundColor,
            depth: enabled ? 3 : -1,
            intensity: 0.65,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 28),
            child: Row(
              children: [
                Icon(icon, color: color, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.labelLarge?.copyWith(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _toggle(
    String key,
    String label,
    bool value,
    NotificationPreferences Function(NotificationPreferences, bool) change,
  ) =>
      SwitchListTile.adaptive(
        key: Key(key),
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: value,
        onChanged: (value) => _update((current) => change(current, value)),
      );
}

class _NotificationSettingsSection extends StatelessWidget {
  const _NotificationSettingsSection({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SettingsCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                NeumorphicIconBadge(
                  icon: icon,
                  iconColor: Theme.of(context).colorScheme.primary,
                  size: 38,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _NotificationPreview extends StatelessWidget {
  const _NotificationPreview({required this.preferences});

  final NotificationPreferences preferences;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              preferences.showTitle
                  ? _sampleTitle
                  : _t('genericTitle', 'Notes Assistant reminder'),
              key: const Key('notification_preview_title'),
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              preferences.showContent
                  ? _sampleBody
                  : _t('genericBody', 'You have a reminder.'),
              key: const Key('notification_preview_body'),
            ),
          ],
        ),
      ),
    );
  }
}

@Preview(name: 'Reminder notification', group: 'Settings', size: Size(360, 120))
Widget notificationPreview() => const Material(
      child: Padding(
        padding: EdgeInsets.all(16),
        child: _NotificationPreview(preferences: NotificationPreferences()),
      ),
    );
