import 'package:clock_analog/services/app_update_service.dart';
import 'package:clock_analog/view/common_widget/app_update_restart.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/settings_view/settings_card.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class AppUpdatePage extends StatefulWidget {
  final AppUpdateService service;
  const AppUpdatePage({super.key, required this.service});
  @override
  State<AppUpdatePage> createState() => _AppUpdatePageState();
}

class _AppUpdatePageState extends State<AppUpdatePage> {
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _run(() async {
          await widget.service.check();
        });
      }
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('appUpdate.pageTitle'.tr())),
        body: StreamBuilder<AppUpdateState>(
          stream: widget.service.states,
          initialData: widget.service.state,
          builder: (context, snapshot) {
            final theme = Theme.of(context);
            final status = snapshot.data!.status;
            final downloaded = status == AppUpdateStatus.downloaded;
            final available = status == AppUpdateStatus.available;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SettingsCard(
                      padding: const EdgeInsets.all(20),
                      child: Row(children: [
                        NeumorphicIconBadge(
                            icon: Icons.system_update_rounded,
                            iconColor: theme.colorScheme.primary,
                            size: 44,
                            iconSize: 26),
                        const SizedBox(width: 16),
                        Expanded(
                            child: Text(
                                ('appUpdate.status${status.name[0].toUpperCase()}${status.name.substring(1)}')
                                    .tr(),
                                style: theme.textTheme.titleMedium)),
                      ]),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'appUpdate.explanation'.tr(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    NeumorphicButton(
                      key: const Key('app_update_page_action'),
                      style: NeumorphicStyle(
                        color: theme.scaffoldBackgroundColor,
                        depth: 3,
                        intensity: 0.65,
                        boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: _busy || status == AppUpdateStatus.downloading
                          ? null
                          : () => _run(() async {
                                if (downloaded) {
                                  await confirmAppUpdateRestart(
                                      context, widget.service);
                                } else if (available) {
                                  await widget.service.start();
                                } else {
                                  await widget.service.check(manual: true);
                                }
                              }),
                      child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                              (downloaded
                                      ? 'appUpdate.restart'
                                      : available
                                          ? 'appUpdate.download'
                                          : 'appUpdate.check')
                                  .tr(),
                              textAlign: TextAlign.center)),
                    ),
                    if (_busy)
                      const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: LinearProgressIndicator()),
                  ]),
            );
          },
        ),
      );
}
