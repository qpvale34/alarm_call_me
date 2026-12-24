import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/template_contact.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const english = Locale('en', 'US');
  const turkish = Locale('tr', 'TR');

  for (final role in ['police', 'soldier']) {
    final defaultPath = 'assets/images/$role.webp';
    final englishPath = 'assets/images/${role}_us.webp';

    test('$role keeps one template ID in both languages', () {
      final template = TemplateContacts.getById(role)!;

      expect(TemplateContacts.all.where((contact) => contact.id == role), [
        template,
      ]);
      expect(template.imagePathForLanguage(english.languageCode), englishPath);
      expect(template.imagePathForLanguage(turkish.languageCode), defaultPath);
    });

    test('$role note loaded from legacy data resolves at display time', () {
      final legacy = _note(
        role,
        'assets/images/$role.png',
        '/private/call_avatars/legacy.avatar.png',
      );
      final note = NoteModel.fromMap(legacy.toMap());

      expect(note.contactId, role);
      expect(note.alarmId, legacy.alarmId);
      expect(note.callerDisplayImagePathForLanguage(english.languageCode),
          englishPath);
      expect(note.callerDisplayImagePathForLanguage(turkish.languageCode),
          defaultPath);
      expect(note.callerNotificationImagePath, defaultPath);
      expect(note.toMap()['contactImagePath'], defaultPath);
      expect(note.toMap()['notificationAvatarPath'],
          legacy.notificationAvatarPath);
    });

    test('$role note with a saved US portrait can return to Turkish', () {
      final note = _note(role, englishPath, englishPath);

      expect(note.callerDisplayImagePathForLanguage(turkish.languageCode),
          defaultPath);
    });
  }

  test('custom and other template portraits stay unchanged', () {
    const customPath = '/private/images/police.webp';
    const customAvatar = '/private/call_avatars/custom.avatar.png';
    const doctorPath = 'assets/images/doctor.webp';
    final custom = _note('custom', customPath, customAvatar);
    final doctor = _note('doctor', doctorPath, doctorPath);
    final fileOverride = _note('police', customPath, customAvatar);

    expect(custom.callerDisplayImagePathForLanguage(english.languageCode),
        customPath);
    expect(custom.callerNotificationImagePath, customAvatar);
    expect(doctor.callerDisplayImagePathForLanguage(english.languageCode),
        doctorPath);
    expect(fileOverride.callerDisplayImagePathForLanguage(english.languageCode),
        customPath);
    expect(fileOverride.callerNotificationImagePath, customAvatar);
  });
}

NoteModel _note(String contactId, String displayPath, String avatarPath) =>
    NoteModel(
      id: 'avatar-note',
      title: 'Avatar',
      contactId: contactId,
      contactName: 'Caller',
      contactImagePath: displayPath,
      notificationAvatarPath: avatarPath,
      alarmTime: DateTime(2027, 1, 1),
      alarmId: 93,
    );
