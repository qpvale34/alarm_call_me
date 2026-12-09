import 'package:clock_analog/res/app_themes.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ThemeCubit extends Cubit<AppThemeType> {
  static const String _themeKey = 'theme_type';

  // Always default to light theme
  ThemeCubit() : super(AppThemeType.light) {
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeKey, AppThemeType.light.name);
    } catch (_) {}
    if (!isClosed) {
      emit(AppThemeType.light);
    }
  }

  Future<void> setTheme(AppThemeType type) async {
    if (!isClosed && state != AppThemeType.light) {
      emit(AppThemeType.light);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeKey, AppThemeType.light.name);
    } catch (_) {}
  }
}
