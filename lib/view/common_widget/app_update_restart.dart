import 'package:clock_analog/services/app_update_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

Future<void> confirmAppUpdateRestart(
  BuildContext context,
  AppUpdateService service,
) async {
  if (service.state.status != AppUpdateStatus.downloaded ||
      ModalRoute.of(context)?.isCurrent == false) {
    return;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('appUpdate.restartTitle'.tr()),
      content: Text('appUpdate.restartBody'.tr()),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text('appUpdate.cancel'.tr()),
        ),
        NeumorphicButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text('appUpdate.restart'.tr()),
        ),
      ],
    ),
  );
  if (confirmed != true ||
      !context.mounted ||
      ModalRoute.of(context)?.isCurrent == false) {
    return;
  }
  final completed = await service.complete();
  if (!completed &&
      context.mounted &&
      ModalRoute.of(context)?.isCurrent != false) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('appUpdate.completeFailed'.tr())),
    );
  }
}
