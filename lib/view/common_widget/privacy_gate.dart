import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

import '../../services/privacy_service.dart';

class PrivacyGate extends StatefulWidget {
  const PrivacyGate({
    super.key,
    required this.child,
    required this.callActive,
    this.service,
  });

  final Widget child;
  final PrivacyService? service;
  final ValueListenable<bool> callActive;

  @override
  State<PrivacyGate> createState() => _PrivacyGateState();
}

class _PrivacyGateState extends State<PrivacyGate> with WidgetsBindingObserver {
  bool _authenticationFailed = false;

  PrivacyService get service => widget.service ?? PrivacyService.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(service.initialize());
  }

  @override
  void didUpdateWidget(covariant PrivacyGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) unawaited(service.initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) service.onBackgrounded();
  }

  Future<void> _unlock() async {
    setState(() => _authenticationFailed = false);
    final success = await service.unlock(
      reason: 'privacyUnlockReason'.tr(),
      cancel: 'privacyCancel'.tr(),
    );
    if (mounted && !success) setState(() => _authenticationFailed = true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([service, widget.callActive]),
      builder: (context, _) {
        final blocked =
            (!service.isReady || service.isLocked) && !widget.callActive.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: blocked,
              child: ExcludeFocus(
                excluding: blocked,
                child: widget.child,
              ),
            ),
            if (blocked) _buildBlocker(context),
          ],
        );
      },
    );
  }

  Widget _buildBlocker(BuildContext context) {
    return Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: service.isReady
                ? Neumorphic(
                    style: const NeumorphicStyle(depth: 4),
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.lock_outline, size: 34),
                        const SizedBox(height: 12),
                        Text(
                          'privacyLocked'.tr(),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed:
                              service.authenticationInProgress ? null : _unlock,
                          child: Text('privacyUnlock'.tr()),
                        ),
                        if (_authenticationFailed)
                          Semantics(
                            liveRegion: true,
                            child: Text('privacyAuthenticationFailed'.tr()),
                          ),
                      ],
                    ),
                  )
                : CircularProgressIndicator(
                    semanticsLabel: 'privacyLoading'.tr(),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Applies the blocker to system Back on the route underneath the app overlay.
class PrivacyBackObserver extends NavigatorObserver {
  PrivacyBackObserver({
    required this.callActive,
    PrivacyService? service,
  }) : service = service ?? PrivacyService.instance {
    this.service.addListener(_update);
    callActive.addListener(_update);
    _update();
  }

  final PrivacyService service;
  final ValueListenable<bool> callActive;
  final _entry = _PrivacyPopEntry();
  ModalRoute<dynamic>? _route;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _route?.unregisterPopEntry(_entry);
    _route = topRoute is ModalRoute<dynamic> ? topRoute : null;
    _route?.registerPopEntry(_entry);
  }

  void _update() {
    _entry.canPopNotifier.value =
        callActive.value || service.isReady && !service.isLocked;
  }

  void dispose() {
    _route?.unregisterPopEntry(_entry);
    _route = null;
    service.removeListener(_update);
    callActive.removeListener(_update);
    _entry.canPopNotifier.dispose();
  }
}

class _PrivacyPopEntry extends PopEntry<Object?> {
  @override
  final ValueNotifier<bool> canPopNotifier = ValueNotifier<bool>(false);
}
