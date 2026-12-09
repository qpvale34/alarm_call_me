import 'package:alarm/alarm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('old alarm JSON restores the original Android delivery path', () {
    final original = NotificationSettings.fromJson({
      'title': 'Note',
      'body': 'Reminder',
    });
    expect(original.androidNotificationOnly, isFalse);
    expect(original.toWire().androidNotificationOnly, isFalse);
  });

  test('notification-only delivery survives persistence and platform encoding',
      () {
    const reminder = NotificationSettings(
      title: 'Note',
      body: 'Reminder',
      androidNoteId: '42',
      androidNotificationOnly: true,
    );
    final restored = NotificationSettings.fromJson(reminder.toJson());
    expect(restored, reminder);
    expect(restored.toWire().androidNotificationOnly, isTrue);
    expect(restored.toWire().androidNoteId, '42');
    expect(restored.toWire().androidUseCallStyle, isFalse);
    final switched = restored.copyWith(androidNotificationOnly: false);
    expect(switched.androidNotificationOnly, isFalse);
    expect(switched.title, restored.title);
  });
}
