import 'package:clock_analog/services/permission_service.dart';
import 'package:clock_analog/view/settings_view/reminder_setup_page.dart';
import 'package:clock_analog/view/tutorial_view/tutorial_view.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Only the first-run permission screen leads into the tutorial.
Future<void> showFirstRunSetup({
  required NavigatorState navigator,
  required bool Function() canShow,
  required Future<bool> Function() isRinging,
  PermissionService? permissionService,
}) async {
  final preferences = await SharedPreferences.getInstance();
  const dismissed = ReminderSetupPage.dismissedPreference;
  if (preferences.getBool(dismissed) == true) return;

  bool homeIsAvailable() =>
      navigator.mounted && !navigator.canPop() && canShow();

  if (await isRinging() || !homeIsAvailable()) return;
  await navigator.push<void>(
    MaterialPageRoute(
      builder: (_) => ReminderSetupPage(permissionService: permissionService),
    ),
  );

  // Skipping or leaving the tutorial must not reopen setup on the next launch.
  await preferences.setBool(dismissed, true);
  if (await isRinging() || !homeIsAvailable()) return;
  await navigator.push<void>(
    MaterialPageRoute(builder: (_) => const TutorialView()),
  );
}
