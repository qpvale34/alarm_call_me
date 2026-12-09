import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

import '../../core/performance_trace.dart';
import '../../model/note_model.dart';
import '../../services/alarm_health_service.dart';
import '../../services/permission_service.dart';
import '../../view_model/bloc/note_bloc/note_cubit.dart';
import 'settings_subpages.dart';

class AlarmHealthPage extends StatefulWidget {
  const AlarmHealthPage({
    super.key,
    this.noteCubit,
    this.permissionService,
    this.healthService,
  });

  final NoteCubit? noteCubit;
  final PermissionService? permissionService;
  final AlarmHealthService? healthService;

  @override
  State<AlarmHealthPage> createState() => _AlarmHealthPageState();
}

class _AlarmHealthPageState extends State<AlarmHealthPage>
    with WidgetsBindingObserver {
  static const _permissionsRows = [
    ('notification', 'alarm_health_notification', Icons.notifications_outlined),
    ('exactAlarm', 'alarm_health_exact_alarm', Icons.alarm),
    ('fullScreenIntent', 'alarm_health_full_screen', Icons.fullscreen),
    ('microphone', 'alarm_health_microphone', Icons.mic_none),
    ('batteryOptimization', 'alarm_health_battery', Icons.battery_saver),
  ];

  static const _metrics = [
    ('note_save_to_ui_ack', 'alarm_health_metric_save'),
    ('db_write_note', 'alarm_health_metric_db'),
    ('alarm_schedule', 'alarm_health_metric_schedule'),
    ('widget_refresh', 'alarm_health_metric_widget'),
  ];

  late final AlarmHealthService _health;
  Map<String, bool> _permissions = const {};
  DateTime? _lastSuccess;
  bool _refreshing = false;
  bool _creatingTest = false;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    _health = widget.healthService ??
        AlarmHealthService(permissionService: widget.permissionService);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (!mounted || _refreshing) return;
    setState(() => _refreshing = true);
    Map<String, bool> permissions = const {};
    DateTime? lastSuccess;
    var failed = false;
    await Future.wait([
      Future.sync(_health.permissionStatuses).then((value) {
        permissions = value;
      }).catchError((Object _) {
        failed = true;
      }),
      Future.sync(_health.lastSuccess).then((value) {
        lastSuccess = value;
      }).catchError((Object _) {
        failed = true;
      }),
    ]);
    if (!mounted) return;
    setState(() {
      _permissions = permissions;
      _lastSuccess = lastSuccess;
      _loadFailed = failed;
      _refreshing = false;
    });
  }

  Future<void> _openPermissions() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => PermissionsSettingsPage(
        permissionService:
            widget.permissionService ?? _health.permissionService,
      ),
    ));
    await _refresh();
  }

  Future<void> _createTestReminder(NoteCubit cubit) async {
    if (_creatingTest) return;
    setState(() => _creatingTest = true);
    final alarmTime = DateTime.now().add(const Duration(minutes: 1));
    try {
      final created = await cubit.createNote(
        title: 'alarm_health_test_title'.tr(),
        textContent: 'alarm_health_test_body'.tr(),
        contactId: 'alarm_health_test',
        contactName: 'alarm_health_test_contact'.tr(),
        alarmTime: alarmTime,
      );
      if (!mounted) return;
      final message = switch (created?.alarmSyncState) {
        AlarmSyncState.ready => 'alarm_health_test_ready'.tr(
            args: [_formatDateTime(created!.alarmTime)],
          ),
        AlarmSyncState.pending => 'alarm_health_test_scheduling'.tr(
            args: [_formatDateTime(created!.alarmTime)],
          ),
        _ => 'alarm_health_test_failed'.tr(),
      };
      _showMessage(message);
    } catch (_) {
      if (mounted) _showMessage('alarm_health_test_failed'.tr());
    } finally {
      if (mounted) {
        setState(() => _creatingTest = false);
        unawaited(_refresh());
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatDateTime(DateTime time) {
    final local = time.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final date = localizations.formatCompactDate(local);
    final clock = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '$date $clock';
  }

  @override
  Widget build(BuildContext context) {
    final cubit = widget.noteCubit ?? context.read<NoteCubit>();
    final now = DateTime.now();
    final offset = now.timeZoneOffset.inMinutes;
    final hours = (offset.abs() ~/ 60).toString().padLeft(2, '0');
    final minutes = (offset.abs() % 60).toString().padLeft(2, '0');
    final utcOffset = 'UTC${offset < 0 ? '-' : '+'}$hours:$minutes';
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        title: Text('alarm_health_title'.tr()),
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _action(
            'alarm_health_refresh',
            Icons.refresh,
            _refreshing ? null : _refresh,
          ),
          const SizedBox(height: 8),
          if (_refreshing) const LinearProgressIndicator(),
          if (_loadFailed) Text('alarm_health_load_failed'.tr()),
          _section('alarm_health_permissions'),
          _action(
            'alarm_health_manage',
            Icons.settings_outlined,
            _openPermissions,
            key: const ValueKey('alarm-health-manage-permissions'),
          ),
          const SizedBox(height: 10),
          for (final (key, label, icon) in _permissionsRows)
            _card(
              label,
              (switch (_permissions[key]) {
                true => 'alarm_health_granted',
                false => 'alarm_health_missing',
                null => 'alarm_health_unknown',
              })
                  .tr(),
              icon,
            ),
          _card(
            'alarm_health_autostart',
            'alarm_health_autostart_unknown'.tr(),
            Icons.play_circle_outline,
          ),
          BlocBuilder<NoteCubit, NoteState>(
            bloc: cubit,
            builder: (context, state) {
              var pending = 0;
              var errors = 0;
              for (final note in cubit.notes) {
                switch (note.alarmSyncState) {
                  case AlarmSyncState.pending:
                  case AlarmSyncState.pendingDelete:
                    pending++;
                  case AlarmSyncState.error:
                    errors++;
                  case AlarmSyncState.ready:
                    break;
                }
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _card('alarm_health_pending', '$pending',
                      Icons.pending_outlined,
                      valueKey: const ValueKey('alarm-health-pending')),
                  _card('alarm_health_errors', '$errors', Icons.error_outline,
                      valueKey: const ValueKey('alarm-health-errors')),
                ],
              );
            },
          ),
          _card(
            'alarm_health_timezone',
            '${now.timeZoneName} ($utcOffset)',
            Icons.public,
          ),
          _card(
            'alarm_health_last_success',
            _lastSuccess == null
                ? 'alarm_health_unknown'.tr()
                : _formatDateTime(_lastSuccess!),
            Icons.history,
          ),
          _action(
            'alarm_health_test_reminder',
            Icons.alarm_add,
            _creatingTest ? null : () => _createTestReminder(cubit),
            key: const ValueKey('alarm-health-test-reminder'),
          ),
          if (_creatingTest)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('alarm_health_test_creating'.tr()),
            ),
          _section('alarm_health_metrics'),
          for (final (metric, label) in _metrics)
            _card(label, _metricValue(PerformanceTrace.summary(metric)),
                Icons.timer_outlined),
        ],
      ),
    );
  }

  String _metricValue(PerformanceSummary? summary) {
    if (summary == null) return 'alarm_health_no_samples'.tr();
    return 'alarm_health_metric_values'.tr(args: [
      '${summary.count}',
      '${summary.p50Ms}',
      '${summary.p95Ms}',
      '${summary.lastMs}',
    ]);
  }

  Widget _section(String label) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(label.tr(), style: Theme.of(context).textTheme.titleMedium),
      );

  Widget _action(String label, IconData icon, VoidCallback? onPressed,
      {Key? key}) {
    final theme = Theme.of(context);
    final color =
        onPressed == null ? theme.disabledColor : theme.colorScheme.primary;
    return NeumorphicButton(
      key: key,
      onPressed: onPressed,
      minDistance: 0,
      padding: const EdgeInsets.all(12),
      style: NeumorphicStyle(
        color: theme.scaffoldBackgroundColor,
        depth: onPressed == null ? 0 : 4,
        intensity: 0.65,
        boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label.tr(),
              style: theme.textTheme.labelLarge?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(String label, String value, IconData icon, {Key? valueKey}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Neumorphic(
        padding: const EdgeInsets.all(12),
        style: NeumorphicStyle(
          color: theme.scaffoldBackgroundColor,
          depth: 4,
          intensity: 0.65,
          boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
        ),
        child: Row(
          children: [
            Neumorphic(
              style: NeumorphicStyle(
                color: theme.scaffoldBackgroundColor,
                depth: 2,
                intensity: 0.7,
                shape: NeumorphicShape.convex,
                boxShape:
                    NeumorphicBoxShape.roundRect(BorderRadius.circular(10)),
              ),
              padding: const EdgeInsets.all(8),
              child: Icon(icon, size: 20, color: theme.colorScheme.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label.tr(), style: theme.textTheme.titleSmall),
                  Text(value, key: valueKey, style: theme.textTheme.bodyMedium),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
