import 'package:clock_analog/services/sound_settings_service.dart';
import 'package:flutter/services.dart';

/// Receives physical key presses only while an incoming call is displayed.
/// Unlike volume-change listeners, this also works at the volume limits.
class CallSilenceKeyService {
  CallSilenceKeyService({
    SoundSettingsService? settings,
    MethodChannel channel = const MethodChannel(
      'com.notecaller.app/call_silence_keys',
    ),
  })  : _settings = settings ?? SoundSettingsService(),
        _channel = channel;

  static CallSilenceKeyService? _active;

  final SoundSettingsService _settings;
  final MethodChannel _channel;

  Future<bool> silenceRingingAlarm(int id) async =>
      await _channel.invokeMethod<bool>('silenceRingingAlarm', id) ?? false;
  Future<void> Function()? _onSilence;
  int _generation = 0;

  Future<void> start(Future<void> Function() onSilence) async {
    final generation = ++_generation;
    _onSilence = onSilence;
    await _settings.load();
    if (generation != _generation) return;
    _active = this;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'key' &&
          call.arguments is String &&
          _settings.current.silencesKey(call.arguments as String)) {
        await _onSilence?.call();
      }
    });
    try {
      await _channel.invokeMethod<void>('setListening', true);
    } on MissingPluginException {
      // Flutter keyboard events remain available on other platforms/tests.
    } on PlatformException {
      // A missing native listener must not prevent answering a call.
    }
  }

  Future<void> stop() async {
    ++_generation;
    _onSilence = null;
    if (_active != this) return;
    _active = null;
    _channel.setMethodCallHandler(null);
    try {
      await _channel.invokeMethod<void>('setListening', false);
    } on MissingPluginException {
      // No native listener was installed.
    } on PlatformException {
      // The activity may already have been destroyed.
    }
  }
}
