import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

@immutable
class NotificationPreferences {
  const NotificationPreferences({
    this.soundEnabled = true,
    this.soundUri,
    this.soundName,
    this.vibrationEnabled = true,
    this.showTitle = true,
    this.showContent = true,
    this.lockScreenContent = true,
    this.headsUp = false,
    this.badge = true,
  });

  final bool soundEnabled;
  final String? soundUri;
  final String? soundName;
  final bool vibrationEnabled;
  final bool showTitle;
  final bool showContent;
  final bool lockScreenContent;
  final bool headsUp;
  final bool badge;

  NotificationPreferences copyWith({
    bool? soundEnabled,
    String? soundUri,
    String? soundName,
    bool clearSound = false,
    bool? vibrationEnabled,
    bool? showTitle,
    bool? showContent,
    bool? lockScreenContent,
    bool? headsUp,
    bool? badge,
  }) =>
      NotificationPreferences(
        soundEnabled: soundEnabled ?? this.soundEnabled,
        soundUri: clearSound ? null : soundUri ?? this.soundUri,
        soundName: clearSound ? null : soundName ?? this.soundName,
        vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
        showTitle: showTitle ?? this.showTitle,
        showContent: showContent ?? this.showContent,
        lockScreenContent: lockScreenContent ?? this.lockScreenContent,
        headsUp: headsUp ?? this.headsUp,
        badge: badge ?? this.badge,
      );

  static const _prefix = 'pref_notification_';

  factory NotificationPreferences._fromStorage(SharedPreferences storage) {
    T? read<T>(String suffix) {
      final value = storage.get('$_prefix$suffix');
      return value is T ? value : null;
    }

    return NotificationPreferences(
      soundEnabled: read<bool>('sound_enabled') ?? true,
      soundUri: read<String>('sound_uri'),
      soundName: read<String>('sound_name'),
      vibrationEnabled: read<bool>('vibration_enabled') ?? true,
      showTitle: read<bool>('show_title') ?? true,
      showContent: read<bool>('show_content') ?? true,
      lockScreenContent: read<bool>('lock_screen_content') ?? true,
      headsUp: read<bool>('heads_up') ?? false,
      badge: read<bool>('badge') ?? true,
    );
  }

  Map<String, Object?> get _storageValues => {
        '${_prefix}sound_enabled': soundEnabled,
        '${_prefix}sound_uri': soundUri,
        '${_prefix}sound_name': soundName,
        '${_prefix}vibration_enabled': vibrationEnabled,
        '${_prefix}show_title': showTitle,
        '${_prefix}show_content': showContent,
        '${_prefix}lock_screen_content': lockScreenContent,
        '${_prefix}heads_up': headsUp,
        '${_prefix}badge': badge,
      };
}

enum NotificationSoundPickResult { selected, cancelled, unavailable }

class NotificationSettingsService {
  static final _instance = NotificationSettingsService._();
  factory NotificationSettingsService() => _instance;
  NotificationSettingsService._();

  static const _channel = MethodChannel(
    'com.notecaller.app/notification_settings',
  );

  final notifier = ValueNotifier(const NotificationPreferences());
  NotificationPreferences get current => notifier.value;

  bool _loaded = false;
  Future<void>? _pending;

  Future<NotificationPreferences> load({bool force = false}) =>
      _serialize(() => _load(force: force));

  Future<NotificationPreferences> _load({bool force = false}) async {
    if (_loaded && !force) return current;
    final storage = await SharedPreferences.getInstance();
    if (force) await storage.reload();
    notifier.value = NotificationPreferences._fromStorage(storage);
    _loaded = true;
    return current;
  }

  Future<void> update(
    NotificationPreferences Function(NotificationPreferences) change,
  ) =>
      _serialize(() async {
        final previous = await _load();
        await _persist(previous, change(previous));
      });

  Future<void> _persist(
    NotificationPreferences previous,
    NotificationPreferences next,
  ) async {
    final storage = await SharedPreferences.getInstance();
    final oldValues = previous._storageValues;
    try {
      for (final entry in next._storageValues.entries) {
        final value = entry.value;
        if (value == oldValues[entry.key]) continue;
        final saved = switch (value) {
          bool flag => await storage.setBool(entry.key, flag),
          String text => await storage.setString(entry.key, text),
          _ => await storage.remove(entry.key),
        };
        if (!saved) throw StateError('Could not persist ${entry.key}');
      }
    } catch (_) {
      _loaded = false;
      await _load(force: true);
      rethrow;
    }
    notifier.value = next;
  }

  Future<NotificationSoundPickResult> pickSound() => _serialize(() async {
        final previous = await _load();
        final result = await _invoke<Map<Object?, Object?>>(
          'pickSound',
          {'uri': previous.soundUri},
        );
        if (result == null) return NotificationSoundPickResult.unavailable;
        if (result['cancelled'] == true) {
          return NotificationSoundPickResult.cancelled;
        }
        final uri = result['uri'];
        final name = result['name'];
        if (result['cancelled'] != false ||
            (uri != null && uri is! String) ||
            (name != null && name is! String)) {
          return NotificationSoundPickResult.unavailable;
        }
        final next = previous.copyWith(clearSound: true).copyWith(
              soundUri: uri as String?,
              soundName: uri == null ? null : name as String?,
            );
        await _persist(previous, next);
        return NotificationSoundPickResult.selected;
      });

  Future<bool?> preview({required String title, required String body}) =>
      _serialize(() => _invoke<bool>(
            'preview',
            {'title': title, 'body': body},
          ));

  Future<bool> openSystemSettings() => _serialize(
        () async => await _invoke<bool>('openSystemSettings') ?? false,
      );

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      final result = await _channel.invokeMethod<Object>(method, arguments);
      return result is T ? result : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<T> _serialize<T>(Future<T> Function() action) {
    final previous = _pending;
    final result = previous == null
        ? Future<T>.sync(action)
        : previous.then((_) => action());
    late final Future<void> pending;
    pending = result.then<void>(
      (_) {
        if (identical(_pending, pending)) _pending = null;
      },
      onError: (Object _, StackTrace __) {
        if (identical(_pending, pending)) _pending = null;
      },
    );
    _pending = pending;
    return result;
  }

  @visibleForTesting
  void resetForTesting() {
    _loaded = false;
    _pending = null;
    notifier.value = const NotificationPreferences();
  }
}
