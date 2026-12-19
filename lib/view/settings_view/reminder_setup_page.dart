import 'dart:io';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/view/settings_view/widgets/permission_status_card.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class ReminderSetupPage extends StatefulWidget {
  const ReminderSetupPage({
    super.key,
    this.permissionService,
    this.firstRun = true,
  });

  static const dismissedPreference = 'reminder_setup.dismissed';
  final PermissionService? permissionService;
  final bool firstRun;

  @override
  State<ReminderSetupPage> createState() => _ReminderSetupPageState();
}

class _ReminderSetupPageState extends State<ReminderSetupPage>
    with WidgetsBindingObserver {
  static const _permissions = [
    ('notification', 'notification', Icons.notifications_active_outlined),
    ('exactAlarm', 'exactAlarm', Icons.alarm),
    ('fullScreenIntent', 'fullScreenIntent', Icons.fullscreen),
    ('batteryOptimization', 'battery', Icons.battery_saver_outlined),
  ];

  late final _permissionService =
      widget.permissionService ?? PermissionService();
  Map<String, bool> _statuses = const {};
  ReminderCallChannelStatus? _callChannelStatus;
  int _statusRead = 0;
  bool _openingSettings = false;
  bool _isXiaomi = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDeviceInfo();
    _refreshStatuses();
  }

  Future<void> _loadDeviceInfo() async {
    if (!Platform.isAndroid) return;
    try {
      final deviceInfo = DeviceInfoPlugin();
      final androidInfo = await deviceInfo.androidInfo;
      final manufacturer = androidInfo.manufacturer.toLowerCase();
      if (!mounted) return;
      setState(() {
        _isXiaomi = manufacturer.contains('xiaomi') ||
            manufacturer.contains('redmi') ||
            manufacturer.contains('poco');
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshStatuses();
  }

  Future<void> _refreshStatuses() async {
    final read = ++_statusRead;
    Map<String, bool> statuses;
    ReminderCallChannelStatus? channelStatus;
    try {
      statuses = await _permissionService.getPermissionStatuses();
      channelStatus = await _permissionService.getReminderCallChannelStatus();
    } catch (error) {
      AppLogger.log('Could not read reminder setup status: $error');
      statuses = const {};
    }
    if (!mounted || read != _statusRead) return;
    setState(() {
      _statuses = statuses;
      _callChannelStatus = channelStatus;
    });
  }

  Future<void> _openSettings(String permission) async {
    if (_openingSettings) return;
    _openingSettings = true;
    var opened = false;
    try {
      opened = await _permissionService.openPermissionSettings(permission);
    } catch (error) {
      AppLogger.log('Could not open reminder setup setting: $error');
    } finally {
      _openingSettings = false;
    }
    if (!mounted || opened) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('alarm_health_permission_failed'.tr())),
    );
  }

  Future<void> _openAutoStart() async {
    if (_openingSettings) return;
    _openingSettings = true;
    try {
      await _permissionService.openAutoStartSettings();
    } catch (error) {
      AppLogger.log('Could not open auto-start setting: $error');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('alarm_health_permission_failed'.tr())),
        );
      }
    } finally {
      _openingSettings = false;
    }
  }

  Widget _buildCallChannelCard(ReminderCallChannelStatus status) {
    final needsAttention = status == ReminderCallChannelStatus.blocked ||
        status == ReminderCallChannelStatus.reduced;
    return PermissionStatusCard(
      key: const ValueKey('reminder-setup-reminderCallChannel'),
      title: 'reminderSetup.callChannelTitle'.tr(),
      description: 'reminderSetup.callChannel'.tr(),
      icon: Icons.phone_in_talk_outlined,
      isGranted: status == ReminderCallChannelStatus.notCreated
          ? null
          : !needsAttention,
      statusLabel: 'reminderSetup.callChannelStatus.${status.name}'.tr(),
      onManage:
          needsAttention ? () => _openSettings('reminderCallChannel') : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final channelStatus = _callChannelStatus;
    final complete = _permissions.every(
          (permission) => _statuses[permission.$1] == true,
        ) &&
        channelStatus != ReminderCallChannelStatus.blocked &&
        channelStatus != ReminderCallChannelStatus.reduced;
    final dismissLabel = switch ((widget.firstRun, complete)) {
      (false, _) => 'reminderSetup.close',
      (true, true) => 'reminderSetup.done',
      (true, false) => 'reminderSetup.later',
    };
    return Scaffold(
      appBar: AppBar(title: Text('reminderSetup.title'.tr())),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                children: [
                  Text(
                    'reminderSetup.intro'.tr(),
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 20),
                  for (final (permission, label, icon) in _permissions) ...[
                    PermissionStatusCard(
                      key: ValueKey('reminder-setup-$permission'),
                      title: 'permissions.$label'.tr(),
                      description: 'reminderSetup.$label'.tr(),
                      icon: icon,
                      isGranted: _statuses[permission],
                      onManage: _statuses[permission] == true
                          ? null
                          : () => _openSettings(permission),
                      showStatusLabel: true,
                    ),
                    if (permission == 'notification' && channelStatus != null)
                      _buildCallChannelCard(channelStatus),
                  ],
                  if (_isXiaomi) ...[
                    PermissionStatusCard(
                      key: const ValueKey('reminder-setup-autostart'),
                      title: 'permissions.autoStart'.tr(),
                      description: 'permissions.autoStartDesc'.tr(),
                      icon: Icons.rocket_launch_outlined,
                      isGranted: null,
                      showStatusLabel: false,
                      onManage: _openAutoStart,
                    ),
                    PermissionStatusCard(
                      key: const ValueKey(
                        'reminder-setup-miui-other-permissions',
                      ),
                      title: 'permissions.miuiOtherTitle'.tr(),
                      description: 'permissions.miuiOtherDesc'.tr(),
                      icon: Icons.security_rounded,
                      isGranted: null,
                      showStatusLabel: false,
                      onManage: () => _openSettings('miuiOtherPermissions'),
                    ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(dismissLabel.tr()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
