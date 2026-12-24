import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/services/ad_policy.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

enum SupportChoice { ad, premium, skip }

/// A null result means back or outside tap. The editor keeps the draft open.
Future<SupportChoice?> chooseSupport(
    BuildContext context, PremiumService service,
    {bool saving = true}) async {
  if (!service.ready) await service.initialize();
  if (!context.mounted || service.unlocked) return SupportChoice.skip;
  if (ModalRoute.of(context)?.isCurrent == false) return null;
  FocusManager.instance.primaryFocus?.unfocus();
  return showDialog<SupportChoice>(
    context: context,
    builder: (_) => _SupportDialog(service: service, saving: saving),
  );
}

Future<void> openSupportSettings(
    BuildContext context, PremiumService service) async {
  final choice = await chooseSupport(context, service, saving: false);
  if (context.mounted && choice != null) {
    await performSupport(context, service, choice);
  }
}

/// Close only the saved draft, even when an incoming call covered it.
Future<void> finishSupportedSave<T>(BuildContext context,
    PremiumService service, SupportChoice choice, T result) async {
  final editor = ModalRoute.of(context);
  await performSupport(context, service, choice);
  if (!context.mounted) return;
  if (editor != null && editor.isActive && !editor.isCurrent) {
    Navigator.of(context).removeRoute(editor, result);
  } else if (editor?.isCurrent == true) {
    Navigator.pop(context, result);
  }
}

/// From the editor this runs only after persistence succeeds.
Future<void> performSupport(
    BuildContext context, PremiumService service, SupportChoice choice) async {
  if (choice == SupportChoice.skip || service.unlocked) return;
  final route = ModalRoute.of(context);
  bool current() => context.mounted && route?.isCurrent != false;
  if (!current()) return;
  try {
    if (choice == SupportChoice.premium) {
      await PremiumPage.open(Navigator.of(context), service: service);
      return;
    }
    final status = await service.watchRewardAd(
      canShow: () =>
          current() &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    if (!context.mounted ||
        !current() ||
        status == PremiumRewardStatus.ignored) {
      return;
    }
    final message = switch (status) {
      PremiumRewardStatus.granted => 'support.thanks',
      PremiumRewardStatus.dismissed => 'support.dismissed',
      _ => 'premium.rewardUnavailable',
    };
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message.tr())));
  } catch (error, stack) {
    AppLogger.error('Support action failed', error, stack);
  }
}

class _SupportDialog extends StatelessWidget {
  const _SupportDialog({required this.service, required this.saving});
  final PremiumService service;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.scaffoldBackgroundColor;
    Widget option(
            SupportChoice choice, IconData icon, Color color, String label) =>
        Expanded(
            child: NeumorphicButton(
          key: Key('support_${choice.name}'),
          onPressed: () => Navigator.pop(context, choice),
          style: NeumorphicStyle(
            depth: 2,
            color: surface,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 16),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(height: 8),
            Text(label.tr(),
                textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
          ]),
        ));
    return Dialog(
      key: const Key('support_dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 520, maxHeight: MediaQuery.sizeOf(context).height * .86),
        child: Neumorphic(
          style: NeumorphicStyle(
              depth: 8,
              intensity: .75,
              color: surface,
              boxShape:
                  NeumorphicBoxShape.roundRect(BorderRadius.circular(26))),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 10),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    const Icon(Icons.favorite_rounded,
                        color: Colors.pinkAccent),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Text('support.title'.tr(),
                            style: theme.textTheme.titleLarge)),
                  ]),
                  const SizedBox(height: 10),
                  Text((saving ? 'support.saveHint' : 'support.summary').tr()),
                  const SizedBox(height: 18),
                  ListenableBuilder(
                      listenable: service,
                      builder: (context, _) {
                        if (service.unlocked) {
                          return Text('premium.activeStatusTitle'.tr());
                        }
                        return IntrinsicHeight(
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                              option(
                                  SupportChoice.ad,
                                  Icons.play_circle_fill_rounded,
                                  Colors.pinkAccent,
                                  'support.ad'),
                              const SizedBox(width: 12),
                              option(
                                  SupportChoice.premium,
                                  Icons.workspace_premium_rounded,
                                  Colors.amber.shade800,
                                  'support.upgrade'),
                            ]));
                      }),
                  const SizedBox(height: 12),
                  Text('support.disclosure'.tr(),
                      style: theme.textTheme.bodySmall,
                      textAlign: TextAlign.center),
                  if (AdPolicy.usingTestAds)
                    Text('premium.testAdLabel'.tr(),
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center),
                  TextButton(
                    key: const Key('support_skip'),
                    onPressed: () => Navigator.pop(context, SupportChoice.skip),
                    child: Text(
                        (saving ? 'support.skip' : 'tutorial.close').tr(),
                        textAlign: TextAlign.center),
                  ),
                ]),
          ),
        ),
      ),
    );
  }
}
