import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

/// Translates [key] through `easy_localization` when a localization delegate
/// is loaded, or falls back to [fallback] in headless/unit-test environments.
String trOrFallback(String key, String fallback, {BuildContext? context}) {
  final translated = context != null && EasyLocalization.of(context) != null
      ? context.tr(key)
      : key.tr();
  return translated == key ? fallback : translated;
}
