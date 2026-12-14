import 'package:clock_analog/services/app_update_service.dart';
import 'package:clock_analog/view/common_widget/app_update_restart.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class AppUpdateNotice extends StatefulWidget {
  final AppUpdateService service;
  final Widget fallback;
  const AppUpdateNotice({
    super.key,
    required this.service,
    this.fallback = const SizedBox.shrink(),
  });
  @override
  State<AppUpdateNotice> createState() => _AppUpdateNoticeState();
}

class _AppUpdateNoticeState extends State<AppUpdateNotice> {
  bool _busy = false;

  Future<void> _act(bool downloaded) async {
    if (_busy || ModalRoute.of(context)?.isCurrent == false) return;
    setState(() => _busy = true);
    try {
      if (downloaded) {
        await confirmAppUpdateRestart(context, widget.service);
      } else {
        await widget.service.start();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<AppUpdateState>(
        stream: widget.service.states,
        initialData: widget.service.state,
        builder: (context, snapshot) {
          final status = snapshot.data!.status;
          if (status != AppUpdateStatus.available &&
              status != AppUpdateStatus.downloading &&
              status != AppUpdateStatus.downloaded) {
            return widget.fallback;
          }
          final downloaded = status == AppUpdateStatus.downloaded;
          return Padding(
            padding: EdgeInsets.fromLTRB(
                16, 8 + MediaQuery.paddingOf(context).top, 16, 4),
            child: Neumorphic(
              key: const Key('app_update_notice'),
              style: NeumorphicStyle(
                color: Theme.of(context).scaffoldBackgroundColor,
                depth: 3,
                boxShape:
                    NeumorphicBoxShape.roundRect(BorderRadius.circular(16)),
              ),
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                NeumorphicIconBadge(
                  icon: downloaded
                      ? Icons.restart_alt_rounded
                      : Icons.system_update_rounded,
                  iconColor: Theme.of(context).colorScheme.primary,
                  size: 36,
                  iconSize: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('appUpdate.title'.tr(),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text((downloaded
                              ? 'appUpdate.ready'
                              : status == AppUpdateStatus.downloading
                                  ? 'appUpdate.downloading'
                                  : 'appUpdate.available')
                          .tr()),
                      if (status != AppUpdateStatus.downloading)
                        Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              key: const Key('app_update_action'),
                              onPressed: _busy ? null : () => _act(downloaded),
                              child: Text((downloaded
                                      ? 'appUpdate.restart'
                                      : 'appUpdate.download')
                                  .tr()),
                            )),
                    ])),
              ]),
            ),
          );
        },
      );
}
