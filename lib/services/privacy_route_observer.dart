import 'dart:async';
import 'package:flutter/widgets.dart';

/// Only actual call routes bypass the application privacy overlay.
class PrivacyCallRouteObserver extends NavigatorObserver {
  PrivacyCallRouteObserver(this.callActive);
  final ValueNotifier<bool> callActive;
  final List<Route<dynamic>> _routes = [];
  bool _disposed = false;
  int _revision = 0;

  void _sync() {
    final name = _routes.isEmpty ? null : _routes.last.settings.name;
    final active = name == 'IncomingCallScreen' || name == 'ActiveCallScreen';
    final revision = ++_revision;
    scheduleMicrotask(() {
      if (!_disposed && revision == _revision) callActive.value = active;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _sync();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _sync();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _sync();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute == null) {
        _routes.removeAt(index);
      } else {
        _routes[index] = newRoute;
      }
    } else if (newRoute != null) {
      _routes.add(newRoute);
    }
    _sync();
  }

  void dispose() {
    _disposed = true;
    _routes.clear();
  }
}
