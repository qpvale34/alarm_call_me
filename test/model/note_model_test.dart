import 'package:clock_analog/model/note_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('NoteModel.copyWith clearing nullable alarm/media state', () {
    test('can turn a repeating media note into a one-off textless note', () {
      final note = NoteModel(
        id: 'n-clear',
        title: 'Alarm',
        textContent: 'Okunacak metin',
        voiceNotePath: '/voice.m4a',
        audioFilePath: '/music.mp3',
        imagePaths: const ['/image.jpg'],
        videoPaths: const ['/video.mp4'],
        links: const ['https://example.test'],
        contactId: 'contact',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 5, 24, 9),
        alarmId: 77,
        repeatDays: const [-1],
      );

      final updated = note.copyWith(
        clearTextContent: true,
        clearVoiceNotePath: true,
        clearAudioFilePath: true,
        clearImagePaths: true,
        clearVideoPaths: true,
        clearLinks: true,
        clearRepeatDays: true,
      );

      expect(updated.textContent, isNull);
      expect(updated.voiceNotePath, isNull);
      expect(updated.audioFilePath, isNull);
      expect(updated.imagePaths, isNull);
      expect(updated.videoPaths, isNull);
      expect(updated.links, isNull);
      expect(updated.repeatDays, isNull);
      expect(updated.isRepeating, isFalse);
    });

    test('persists retry and snooze state and can clear an acknowledged snooze',
        () {
      final snoozeUntil = DateTime(2026, 5, 24, 9, 10);
      final note = NoteModel(
        id: 'n-sync',
        title: 'Retry',
        contactId: 'contact',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 5, 24, 9),
        alarmId: 91,
        alarmSyncState: AlarmSyncState.error,
        alarmSyncUpdatedAt: DateTime(2026, 5, 24, 8, 59),
        alarmSyncError: 'platform failed',
        snoozeDuration: 10,
        snoozeUntil: snoozeUntil,
        snoozeAlarmId: -91,
      );

      final restored = NoteModel.fromMap(note.toMap());

      expect(restored.alarmSyncState, AlarmSyncState.error);
      expect(restored.alarmSyncError, 'platform failed');
      expect(restored.snoozeUntil, snoozeUntil);
      expect(restored.snoozeAlarmId, -91);

      final cleared = restored.copyWith(
        alarmSyncState: AlarmSyncState.ready,
        clearAlarmSyncError: true,
        clearSnoozeDuration: true,
        clearSnoozeUntil: true,
        clearSnoozeAlarmId: true,
      );
      expect(cleared.alarmSyncState, AlarmSyncState.ready);
      expect(cleared.alarmSyncError, isNull);
      expect(cleared.snoozeUntil, isNull);
      expect(cleared.snoozeAlarmId, isNull);
    });

    test('keeps full-quality display avatar separate from notification avatar',
        () {
      final note = NoteModel(
        id: 'n-avatar',
        title: 'Avatar',
        contactId: 'assistant',
        contactName: 'Ada',
        contactImagePath: 'assets/images/asistant.png',
        notificationAvatarPath: '/private/call_avatars/ada.avatar',
        alarmTime: DateTime(2026, 5, 24, 9),
        alarmId: 93,
      );

      final restored = NoteModel.fromMap(note.toMap());

      expect(
          restored.notificationAvatarPath, '/private/call_avatars/ada.avatar');
      expect(restored.callerDisplayImagePath, 'assets/images/asistant.webp');
      expect(restored.callerNotificationImagePath,
          '/private/call_avatars/ada.avatar');
    });

    test('future snooze becomes the next occurrence of an expired one-off note',
        () {
      final snoozeUntil = DateTime.now().add(const Duration(minutes: 10));
      final note = NoteModel(
        id: 'n-snoozed-one-off',
        title: 'Snoozed',
        contactId: 'contact',
        contactName: 'Ada',
        alarmTime: DateTime.now().subtract(const Duration(minutes: 1)),
        alarmId: 92,
        snoozeUntil: snoozeUntil,
        snoozeAlarmId: -92,
      );

      expect(note.hasPendingSnooze, isTrue);
      expect(note.nextAlarmTime, snoozeUntil);
    });

    test('implements value equality, hashCode, and unmodifiable lists', () {
      final created = DateTime(2026, 5, 24, 8, 0);
      final updated = DateTime(2026, 5, 24, 8, 5);
      final left = NoteModel(
        id: 'n-eq',
        title: 'Equality',
        textContent: 'Read me',
        imagePaths: const ['/img1.png'],
        repeatDays: const [0, 2],
        contactId: 'assistant',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 5, 24, 9),
        alarmId: 101,
        createdAt: created,
        updatedAt: updated,
      );
      final right = left.copyWith();

      expect(left, equals(right));
      expect(left.hashCode, equals(right.hashCode));
      expect(left.hasMultimedia, isTrue);
      expect(left.hasTextToRead, isTrue);
      expect(() => left.imagePaths!.add('/img2.png'), throwsUnsupportedError);
      expect(() => left.repeatDays!.add(4), throwsUnsupportedError);
    });

    test(
        'round-trips multiple voice recordings and deduplicates the legacy path',
        () {
      final note = NoteModel(
        id: 'n-voices',
        title: 'Recordings',
        voiceNotePath: '/voice/first.m4a',
        voiceNotePaths: const ['/voice/first.m4a', '/voice/second.m4a'],
        contactId: 'contact',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 5, 24, 9),
        alarmId: 103,
      );

      final restored = NoteModel.fromMap(note.toMap());
      expect(restored.allVoiceNotePaths,
          ['/voice/first.m4a', '/voice/second.m4a']);
      expect(restored.voiceNotePath, '/voice/first.m4a');
      expect(restored.copyWith(clearVoiceNotePath: true).hasVoice, isFalse);
    });

    test('round-trips independent title background palette', () {
      final note = NoteModel(
        id: 'n-title-color',
        title: 'Arayan kişi - Not Başlığı',
        contactId: 'assistant',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 5, 24, 9),
        alarmId: 102,
        colorPalette: 'ocean',
        titleColorPalette: 'rose',
      );

      final restored = NoteModel.fromMap(note.toMap());
      expect(restored.colorPalette, 'ocean');
      expect(restored.titleColorPalette, 'rose');
      expect(restored.copyWith(clearTitleColorPalette: true).titleColorPalette,
          isNull);
    });

    test('reader voice survives edits and can revert to the default', () {
      final oldNote = NoteModel(
          id: 'legacy',
          title: 'Title',
          contactId: 'a',
          contactName: 'A',
          alarmTime: DateTime(2030),
          alarmId: 1);
      final oldRow = oldNote.toMap()
        ..remove('readerVoiceName')
        ..remove('readerVoiceLocale');
      expect(NoteModel.fromMap(oldRow).readerVoice, isNull);
      final selected = oldNote.copyWith(
          readerVoiceName: 'voice', readerVoiceLocale: 'en-US');
      final restored =
          NoteModel.fromMap(selected.toMap()).copyWith(title: 'Edited');
      expect(restored.readerVoice, ('voice', 'en-US'));
      expect(restored.copyWith(clearReaderVoice: true).readerVoice, isNull);
    });
  });
}
