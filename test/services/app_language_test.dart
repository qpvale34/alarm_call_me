import 'dart:ui';

import 'package:clock_analog/services/app_language.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('region sets the default independently of the device language', () {
    expect(AppLanguage.resolve(null, const Locale('en', 'TR')),
        const Locale('tr'));
    expect(AppLanguage.resolve(null, const Locale('tr', 'DE')),
        const Locale('en'));
    expect(AppLanguage.resolve(null, const Locale('tr')), const Locale('en'));
    expect(AppLanguage.resolve('ar', const Locale('fr', 'TR')),
        const Locale('tr'));
    expect(AppLanguage.resolve('ar', const Locale('ar', 'EG')),
        const Locale('en'));
  });

  test('a saved choice wins over region and survives background reads',
      () async {
    expect(AppLanguage.resolve('en-US', const Locale('tr', 'TR')),
        const Locale('en'));
    expect(AppLanguage.resolve('tr_TR', const Locale('en', 'US')),
        const Locale('tr'));
    SharedPreferences.setMockInitialValues({'locale': 'tr_TR'});
    expect(await AppLanguage.load(initialize: true), const Locale('tr'));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('locale'), 'tr');
    await prefs.setString('locale', 'en');
    expect(await AppLanguage.load(), const Locale('en'));
  });
}
