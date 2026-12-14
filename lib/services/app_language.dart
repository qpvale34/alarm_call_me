import 'dart:io';
import 'dart:ui';

import 'package:clock_analog/core/logger.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class AppLanguage {
  // EasyLocalization and the native alarm service read this same preference.
  static const _key = 'locale';
  static const _channel = MethodChannel('com.notecaller.app/widget');

  static Locale resolve(String? saved, Locale device) {
    final code = saved?.split(RegExp('[-_]')).first.toLowerCase();
    if (code == 'tr' || code == 'en') return Locale(code!);
    return Locale(device.countryCode?.toUpperCase() == 'TR' ? 'tr' : 'en');
  }

  static Future<Locale> load({bool initialize = false}) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_key);
    final resolved = resolve(saved, PlatformDispatcher.instance.locale);
    if (initialize && saved != resolved.languageCode) {
      await preferences.setString(_key, resolved.languageCode);
    }
    return resolved;
  }

  static Future<void> syncAndroid(Locale locale) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('syncAppLanguage', locale.languageCode);
    } on PlatformException catch (error) {
      AppLogger.log('Android language sync failed: $error');
    } on MissingPluginException {
      // Background Flutter engines have no activity channel.
    }
  }
}
