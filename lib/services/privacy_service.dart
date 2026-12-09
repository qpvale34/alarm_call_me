import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum WidgetPrivacyMode { full, titleOnly, hidden }

class PrivacyService extends ChangeNotifier {
  PrivacyService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.notecaller.app/privacy');

  static final PrivacyService instance = PrivacyService();
  static const _lockPreference = 'privacy_lock_enabled';

  final MethodChannel _channel;
  SharedPreferences? _preferences;
  Future<void>? _initialization;
  Future<bool>? _authentication;
  bool _enabled = false;
  bool _ready = false;
  bool _locked = true;
  bool _backgroundedDuringAuthentication = false;
  bool _changingLock = false;
  bool _lockOnEnable = false;
  bool _changingWidgetMode = false;
  WidgetPrivacyMode _widgetMode = WidgetPrivacyMode.hidden;

  bool get ready => _ready;
  bool get isReady => _ready;
  bool get isEnabled => _enabled;
  bool get isLocked => _locked;
  bool get authenticationInProgress => _authentication != null;
  WidgetPrivacyMode get widgetMode => _widgetMode;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    bool? savedEnabled;
    try {
      _preferences = await SharedPreferences.getInstance();
      savedEnabled = _preferences!.getBool(_lockPreference) ?? false;
    } catch (_) {
      // Consult the native preference when the Dart preference cannot be read.
    }

    final nativeEnabled = await _invoke<bool>('getEnabled');
    _enabled = savedEnabled == true ||
        nativeEnabled == true ||
        (savedEnabled == null && nativeEnabled == null);
    _locked = _enabled;
    if (nativeEnabled == true && savedEnabled != true) {
      await _saveLockPreference(true);
    }

    final nativeMode = await _invoke<String>('getWidgetPrivacyMode');
    _widgetMode = switch (nativeMode) {
      'full' => WidgetPrivacyMode.full,
      'titleOnly' => WidgetPrivacyMode.titleOnly,
      _ => WidgetPrivacyMode.hidden,
    };
    _ready = true;
    notifyListeners();
  }

  Future<bool> get availability async =>
      await _invoke<bool>('availability') ?? false;

  Future<bool> authenticate({required String reason, required String cancel}) {
    final pending = _authentication;
    if (pending != null) return pending;
    final operation = _invoke<bool>('authenticate', {
      'reason': reason,
      'cancel': cancel,
    }).then((success) {
      final relock = _backgroundedDuringAuthentication && success != true;
      _backgroundedDuringAuthentication = false;
      if (relock) lock();
      return success == true;
    }).whenComplete(() {
      _authentication = null;
      notifyListeners();
    });
    _authentication = operation;
    notifyListeners();
    return operation;
  }

  Future<bool> setLockEnabled(
    bool enabled, {
    required String reason,
    required String cancel,
  }) async {
    await initialize();
    if (_changingLock || authenticationInProgress || _locked && _enabled) {
      return false;
    }
    if (_enabled == enabled) return true;

    _changingLock = true;
    try {
      if (!await authenticate(reason: reason, cancel: cancel)) return false;

      // Persist opt-in before enabling natively. Remove the mirror only after
      // native disable succeeds, so a partial write keeps protection active.
      if (enabled) {
        if (!await _saveLockPreference(true)) return false;
        _enabled = true;
        if (_lockOnEnable) lock();
      }
      final saved = await _invoke<bool>('setLockEnabled', {'enabled': enabled});
      if (saved != true) {
        if (enabled) lock();
        return false;
      }
      if (!enabled && !await _saveLockPreference(false)) return false;

      _enabled = enabled;
      if (!enabled) _locked = false;
      return true;
    } finally {
      _changingLock = false;
      _lockOnEnable = false;
      notifyListeners();
    }
  }

  Future<bool> unlock({required String reason, required String cancel}) async {
    await initialize();
    if (!_locked) return true;
    if (!await authenticate(reason: reason, cancel: cancel)) return false;
    _locked = false;
    notifyListeners();
    return true;
  }

  void onBackgrounded() {
    if (authenticationInProgress) {
      _backgroundedDuringAuthentication = true;
    } else {
      lock();
    }
  }

  void lock() {
    if (_changingLock) _lockOnEnable = true;
    if (!_enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  Future<bool> setWidgetMode(WidgetPrivacyMode mode) async {
    await initialize();
    if (_changingWidgetMode || _locked) return false;
    _changingWidgetMode = true;
    try {
      final saved =
          await _invoke<bool>('setWidgetPrivacy', {'mode': mode.name});
      if (saved != true) return false;
      _widgetMode = mode;
      notifyListeners();
      return true;
    } finally {
      _changingWidgetMode = false;
    }
  }

  Future<bool> _saveLockPreference(bool enabled) async {
    try {
      _preferences ??= await SharedPreferences.getInstance();
      return await _preferences!.setBool(_lockPreference, enabled);
    } catch (_) {
      return false;
    }
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } catch (_) {
      return null;
    }
  }
}
