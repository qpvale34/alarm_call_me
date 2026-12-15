import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/settings_view/premium_page.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class PremiumRewardDialog extends StatefulWidget {
  const PremiumRewardDialog({super.key, required this.service});

  final PremiumService service;

  @override
  State<PremiumRewardDialog> createState() => _PremiumRewardDialogState();
}

class _PremiumRewardDialogState extends State<PremiumRewardDialog> {
  bool _busy = false;
  String? _message;

  bool get _current => mounted && ModalRoute.isCurrentOf(context) == true;

  Future<void> _accept() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final status = await widget.service.watchRewardAd(
      canShow: () =>
          _current &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
    if (!mounted) return;
    if (_current && widget.service.unlocked) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _busy = false;
      _message = switch (status) {
        PremiumRewardStatus.dismissed => 'premium.rewardDismissed',
        PremiumRewardStatus.failed => 'premium.rewardFailed',
        _ => 'premium.rewardUnavailable',
      };
    });
  }

  Future<void> _options() async {
    await PremiumPage.open(Navigator.of(context), service: widget.service);
    if (!mounted) return;
    if (_current && widget.service.unlocked) {
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final palette = VoiceCustomizationService().current.noteTextColorPalette;
    final accent = dark ? palette.darkAccent : palette.lightAccent;
    const rose = NoteTextColorPalette.rose;
    final surface = theme.scaffoldBackgroundColor;
    return Dialog(
      key: const Key('premium-reward-dialog'),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 520,
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Neumorphic(
          style: NeumorphicStyle(
            depth: 8,
            intensity: 0.75,
            color: surface,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(26)),
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Neumorphic(
                    style: const NeumorphicStyle(
                      depth: 3,
                      boxShape: NeumorphicBoxShape.circle(),
                    ),
                    padding: const EdgeInsets.all(9),
                    child: Icon(Icons.workspace_premium_rounded, color: accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                      child: Text('premium.title'.tr(),
                          style: theme.textTheme.titleLarge)),
                ]),
                const SizedBox(height: 18),
                Text('premium.rewardQuestion'.tr(),
                    style: theme.textTheme.bodyLarge),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                      liveRegion: true,
                      child: Text(_message!.tr(),
                          style: TextStyle(color: theme.colorScheme.error))),
                ],
                const SizedBox(height: 20),
                NeumorphicButton(
                  key: const Key('premium-reward-accept'),
                  onPressed: _busy ? null : _accept,
                  style: NeumorphicStyle(
                    depth: 2,
                    color: surface,
                    boxShape:
                        NeumorphicBoxShape.roundRect(BorderRadius.circular(14)),
                  ),
                  padding:
                      const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_busy)
                          const SizedBox.square(
                              dimension: 22,
                              child: CircularProgressIndicator(strokeWidth: 2))
                        else
                          Icon(Icons.play_circle_fill_rounded,
                              color: dark ? rose.darkAccent : rose.lightAccent),
                        const SizedBox(width: 8),
                        Flexible(
                            child: Text('premium.rewardAccept'.tr(),
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium)),
                      ]),
                ),
                const SizedBox(height: 8),
                Wrap(alignment: WrapAlignment.spaceBetween, children: [
                  TextButton(
                    key: const Key('premium-reward-decline'),
                    onPressed: () => Navigator.pop(context),
                    child: Text('premium.rewardDecline'.tr()),
                  ),
                  TextButton(
                    onPressed: _busy ? null : _options,
                    child: Text('premium.options'.tr()),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
