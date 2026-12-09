import 'package:shared_preferences/shared_preferences.dart';

class TrashPreferences {
  static const enabledKey = 'trash_enabled';
  Future<bool> get enabled async {
    try {
      return (await SharedPreferences.getInstance()).getBool(enabledKey) ??
          true;
    } catch (_) {
      return true;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    await (await SharedPreferences.getInstance()).setBool(enabledKey, enabled);
  }
}
