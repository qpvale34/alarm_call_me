import 'package:easy_localization/easy_localization.dart';

/// Translates [key] through `easy_localization` when a localization delegate
/// is loaded, or falls back to [fallback] in headless/unit-test environments.
String trOrFallback(String key, String fallback) {
  final translated = key.tr();
  return translated == key ? fallback : translated;
}
