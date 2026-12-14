import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/deep_link_router.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await VoiceCustomizationService().load(force: true);
  });

  test('normal and snoozed notes never request a task removal warning', () {
    final note = NoteModel(
      id: 'no-kill-warning',
      title: 'Reminder',
      contactId: 'c1',
      contactName: 'Ada',
      alarmTime: DateTime(2027, 1, 1, 9),
      alarmId: 456,
    );
    for (final settings in [
      NoteAlarmService.buildAlarmSettings(note, note.alarmTime),
      NoteAlarmService.buildSnoozeSettings(note, note.alarmTime),
    ]) {
      expect(settings.warningNotificationOnKill, isFalse);
    }
  });

  test(
      'saved default ringtone applies to normal and snoozed notes, custom wins',
      () async {
    await VoiceCustomizationService().update(
      const UserCustomizationPreferences(defaultRingtonePath: '/app/saved.mp3'),
    );
    final note = NoteModel(
      id: 'sound-default',
      title: 'Call',
      contactId: 'c1',
      contactName: 'Ada',
      alarmTime: DateTime(2027, 1, 1, 9),
      alarmId: 456,
    );
    expect(
        NoteAlarmService.buildAlarmSettings(note, note.alarmTime)
            .assetAudioPath,
        '/app/saved.mp3');
    expect(
        NoteAlarmService.buildSnoozeSettings(note, note.alarmTime)
            .assetAudioPath,
        '/app/saved.mp3');
    final custom = note.copyWith(ringtonePath: '/app/custom.mp3');
    expect(
        NoteAlarmService.buildAlarmSettings(custom, custom.alarmTime)
            .assetAudioPath,
        '/app/custom.mp3');
    expect(
        NoteAlarmService.buildSnoozeSettings(custom, custom.alarmTime)
            .assetAudioPath,
        '/app/custom.mp3');
  });

  group('NoteAlarmService.resolveScheduledTime', () {
    test(
      'daily repeat ignores stored date and schedules next same-day slot when time is ahead',
      () {
        final note = NoteModel(
          id: 'n0',
          title: 'Daily call',
          contactId: 'c1',
          contactName: 'Ada',
          alarmTime: DateTime(2026, 5, 20, 9),
          alarmId: 41,
          repeatDays: const [-1],
        );

        final next = NoteAlarmService.resolveScheduledTime(
          note,
          now: DateTime(2026, 4, 6, 8, 30),
          repeatingOnly: true,
        );

        expect(next, DateTime(2026, 4, 6, 9));
      },
    );

    test(
      'daily repeat schedules tomorrow at same time when today slot already passed',
      () {
        final note = NoteModel(
          id: 'n0b',
          title: 'Daily call tomorrow',
          contactId: 'c1',
          contactName: 'Ada',
          alarmTime: DateTime(2026, 1, 1, 9),
          alarmId: 410,
          repeatDays: const [-1],
        );

        final next = NoteAlarmService.resolveScheduledTime(
          note,
          now: DateTime(2026, 4, 6, 9, 5),
          repeatingOnly: true,
        );

        expect(next, DateTime(2026, 4, 7, 9));
      },
    );

    test('returns next selected weekday after current slot passes', () {
      final note = NoteModel(
        id: 'n1',
        title: 'Weekly call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 42,
        repeatDays: const [0],
      );

      final next = NoteAlarmService.resolveScheduledTime(
        note,
        now: DateTime(2026, 4, 6, 9, 5),
        repeatingOnly: true,
      );

      expect(next, DateTime(2026, 4, 13, 9));
    });

    test('returns nearest selected weekday when multiple weekly days exist',
        () {
      final note = NoteModel(
        id: 'n1b',
        title: 'Weekly multi-day call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 420,
        repeatDays: const [1, 4], // Tuesday, Friday
      );

      final next = NoteAlarmService.resolveScheduledTime(
        note,
        now: DateTime(2026, 4, 6, 9, 5), // Monday after slot
        repeatingOnly: true,
      );

      expect(next, DateTime(2026, 4, 7, 9));
    });

    test('returns null for disabled notes', () {
      final note = NoteModel(
        id: 'n2',
        title: 'Disabled call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 43,
        repeatDays: const [0],
        isEnabled: false,
      );

      final next = NoteAlarmService.resolveScheduledTime(
        note,
        now: DateTime(2026, 4, 6, 8),
      );

      expect(next, isNull);
    });

    test('requires repeating note when repeatingOnly is true', () {
      final note = NoteModel(
        id: 'n3',
        title: 'One-off call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 44,
      );

      final next = NoteAlarmService.resolveScheduledTime(
        note,
        now: DateTime(2026, 4, 6, 8),
        repeatingOnly: true,
      );

      expect(next, isNull);
    });
  });

  group('NoteAlarmService.buildAlarmSettings', () {
    test('uses fallback ringtone when note has none', () {
      final note = NoteModel(
        id: 'n4',
        title: 'Call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 45,
      );

      final settings = NoteAlarmService.buildAlarmSettings(
        note,
        DateTime(2026, 4, 6, 9),
      );

      expect(settings.assetAudioPath, 'assets/audio/tune.mp3');
      expect(settings.id, 45);
    });

    test('normal alarm carries single-owner Android call presentation data',
        () {
      final note = NoteModel(
        id: 'presentation-call',
        title: 'Call content',
        contactId: 'c1',
        contactName: 'Ada',
        contactImagePath: '/tmp/ada.jpg',
        notificationAvatarPath: '/app/avatar/ada.avatar',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 46,
      );

      final settings = NoteAlarmService.buildAlarmSettings(
        note,
        DateTime(2026, 4, 6, 9),
      );

      expect(settings.notificationSettings.androidUseCallStyle, isTrue);
      expect(settings.notificationSettings.androidLargeIconPath,
          '/app/avatar/ada.avatar');
      expect(settings.notificationSettings.androidNoteId, note.id);
    });

    test('snooze uses the same avatar and incoming call actions', () {
      final note = NoteModel(
        id: 'presentation-snooze',
        title: 'Snoozed content',
        contactId: 'c1',
        contactName: 'Ada',
        contactImagePath: '/tmp/ada.jpg',
        notificationAvatarPath: '/app/avatar/ada.avatar',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 47,
      );

      final settings = NoteAlarmService.buildSnoozeSettings(
        note,
        DateTime(2026, 4, 6, 9, 5),
      );

      expect(settings.notificationSettings.title, 'Ada (Ertelendi)');
      expect(settings.notificationSettings.androidLargeIconPath,
          '/app/avatar/ada.avatar');
      expect(settings.notificationSettings.stopButton, 'Reddet');
      expect(settings.notificationSettings.androidUseCallStyle, isTrue);
    });
  });

  group('NoteAlarmService.isAuthorizedCallActionTarget', () {
    final now = DateTime(2026, 5, 25, 12);

    test('accepts a due alarm only for its payload note', () {
      final note = NoteModel(
        id: 'secure-call',
        title: 'Call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: now,
        alarmId: 55,
      );
      final alarm = NoteAlarmService.buildAlarmSettings(note, now);

      expect(
        NoteAlarmService.isAuthorizedCallActionTarget(
          alarm,
          noteId: note.id,
          now: now,
        ),
        isTrue,
      );
      expect(
        NoteAlarmService.isAuthorizedCallActionTarget(
          alarm,
          noteId: 'forged-note',
          now: now,
        ),
        isFalse,
      );
    });

    test('rejects an action URI targeting a future scheduled alarm', () {
      final note = NoteModel(
        id: 'future-call',
        title: 'Future',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: now.add(const Duration(minutes: 5)),
        alarmId: 56,
      );
      final alarm = NoteAlarmService.buildAlarmSettings(note, note.alarmTime);

      expect(
        NoteAlarmService.isAuthorizedCallActionTarget(
          alarm,
          noteId: note.id,
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('NoteAlarmService.shouldSkipStartupSchedule', () {
    test('does not skip future occurrence inside 15-minute window', () {
      final shouldSkip = NoteAlarmService.shouldSkipStartupSchedule(
        DateTime(2026, 4, 6, 9, 5),
        now: DateTime(2026, 4, 6, 9),
      );

      expect(shouldSkip, isFalse);
    });

    test('skips only recently missed startup occurrence', () {
      final shouldSkip = NoteAlarmService.shouldSkipStartupSchedule(
        DateTime(2026, 4, 6, 8, 55),
        now: DateTime(2026, 4, 6, 9),
      );

      expect(shouldSkip, isTrue);
    });
  });

  group('NoteAlarmService.daily rolling horizon smoke', () {
    test('precomputes a continuous daily window at the same hour', () {
      final note = NoteModel(
        id: 'n5',
        title: 'Rolling daily call',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 1, 1, 9),
        alarmId: 500,
        repeatDays: const [-1],
      );

      final window = NoteAlarmService.dailyOccurrences(
        note,
        now: DateTime(2026, 4, 6, 9, 5),
        coverageDays: 3,
      );

      expect(
        window,
        [
          DateTime(2026, 4, 7, 9),
          DateTime(2026, 4, 8, 9),
          DateTime(2026, 4, 9, 9),
        ],
      );
    });

    test('matches derived daily occurrence ids across the rolling window', () {
      final note = NoteModel(
        id: 'n6',
        title: 'Rolling id ownership',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 1, 1, 9),
        alarmId: 501,
        repeatDays: const [-1],
      );

      final occurrenceId = NoteAlarmService.dailyOccurrenceAlarmId(
        note,
        DateTime(2026, 4, 7, 9),
      );

      final ownsAlarm = NoteAlarmService.ownsAlarmId(
        note,
        occurrenceId,
        now: DateTime(2026, 4, 6, 9, 5),
      );

      expect(ownsAlarm, isTrue);
    });
  });

  group('NoteAlarmService.daily coverage planning', () {
    test('returns only missing daily occurrence settings', () {
      final note = NoteModel(
        id: 'n7',
        title: 'Daily partial coverage',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 1, 1, 9),
        alarmId: 700,
        repeatDays: const [-1],
      );
      final now = DateTime(2026, 4, 6, 8);
      final firstOccurrence = DateTime(2026, 4, 6, 9);
      final existingAlarm = NoteAlarmService.buildAlarmSettings(
        note,
        firstOccurrence,
        alarmId: NoteAlarmService.dailyOccurrenceAlarmId(
          note,
          firstOccurrence,
        ),
      );

      final missing = NoteAlarmService.missingDailyAlarmSettings(
        note,
        [existingAlarm],
        now: now,
        coverageDays: 3,
      );

      expect(missing.map((settings) => settings.dateTime), [
        DateTime(2026, 4, 7, 9),
        DateTime(2026, 4, 8, 9),
      ]);
      expect(
        missing.map((settings) => settings.id),
        [
          NoteAlarmService.dailyOccurrenceAlarmId(
            note,
            DateTime(2026, 4, 7, 9),
          ),
          NoteAlarmService.dailyOccurrenceAlarmId(
            note,
            DateTime(2026, 4, 8, 9),
          ),
        ],
      );
    });

    test('does not duplicate fully covered daily window', () {
      final note = NoteModel(
        id: 'n8',
        title: 'Daily full coverage',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 1, 1, 9),
        alarmId: 800,
        repeatDays: const [-1],
      );
      final now = DateTime(2026, 4, 6, 8);
      final existingAlarms = NoteAlarmService.dailyOccurrences(
        note,
        now: now,
        coverageDays: 2,
      ).map(
        (time) => NoteAlarmService.buildAlarmSettings(
          note,
          time,
          alarmId: NoteAlarmService.dailyOccurrenceAlarmId(note, time),
        ),
      );

      final missing = NoteAlarmService.missingDailyAlarmSettings(
        note,
        existingAlarms.toList(),
        now: now,
        coverageDays: 2,
      );

      expect(missing, isEmpty);
    });

    test('does not duplicate a payload-owned occurrence with a legacy id', () {
      final note = NoteModel(
        id: 'n8b',
        title: 'Daily migrated occurrence',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 1, 1, 9),
        alarmId: 801,
        repeatDays: const [-1],
      );
      final now = DateTime(2026, 4, 6, 8);
      final occurrence = DateTime(2026, 4, 6, 9);
      final legacyIdAlarm = NoteAlarmService.buildAlarmSettings(
        note,
        occurrence,
        alarmId: -78901,
      );

      final missing = NoteAlarmService.missingDailyAlarmSettings(
        note,
        [legacyIdAlarm],
        now: now,
        coverageDays: 2,
      );

      expect(missing.map((settings) => settings.dateTime), [
        DateTime(2026, 4, 7, 9),
      ]);
    });
  });

  group('NoteAlarmService.startup planning helpers', () {
    test('detects future alarm by payload note ownership', () {
      final note = NoteModel(
        id: 'n9',
        title: 'Weekly future',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 900,
        repeatDays: const [0],
      );
      final alarm = NoteAlarmService.buildAlarmSettings(
        note,
        DateTime(2026, 4, 13, 9),
      );

      final hasFuture = NoteAlarmService.hasFutureAlarmForNote(
        note,
        [alarm],
        now: DateTime(2026, 4, 6, 10),
      );

      expect(hasFuture, isTrue);
    });

    test('ignores past alarms when deciding weekly startup schedule', () {
      final note = NoteModel(
        id: 'n10',
        title: 'Weekly past',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: DateTime(2026, 4, 6, 9),
        alarmId: 1000,
        repeatDays: const [0],
      );
      final alarm = NoteAlarmService.buildAlarmSettings(
        note,
        DateTime(2026, 4, 6, 9),
      );

      final hasFuture = NoteAlarmService.hasFutureAlarmForNote(
        note,
        [alarm],
        now: DateTime(2026, 4, 6, 10),
      );

      expect(hasFuture, isFalse);
    });

    test(
        'isAlarmCurrentlyRingingOrDue matches due alarms and rejects future alarms within 2 minutes',
        () {
      final now = DateTime(2026, 4, 6, 10, 0);
      final note = NoteModel(
        id: 'n-window',
        title: 'Window test',
        contactId: 'c1',
        contactName: 'Ada',
        alarmTime: now,
        alarmId: 1001,
      );

      final dueOneMinuteAgo = NoteAlarmService.buildAlarmSettings(
        note,
        now.subtract(const Duration(minutes: 1)),
      );
      final futureInOneMinute = NoteAlarmService.buildAlarmSettings(
        note,
        now.add(const Duration(minutes: 1)),
      );
      final expiredFiveMinutesAgo = NoteAlarmService.buildAlarmSettings(
        note,
        now.subtract(const Duration(minutes: 5)),
      );

      expect(
        NoteAlarmService.isAlarmCurrentlyRingingOrDue(dueOneMinuteAgo, now),
        isTrue,
      );
      expect(
        NoteAlarmService.isAlarmCurrentlyRingingOrDue(futureInOneMinute, now),
        isFalse,
      );
      expect(
        NoteAlarmService.isAlarmCurrentlyRingingOrDue(
          futureInOneMinute,
          now,
          activeRingingIds: const [1001],
        ),
        isTrue,
      );
      expect(
        NoteAlarmService.isAlarmCurrentlyRingingOrDue(
          expiredFiveMinutesAgo,
          now,
        ),
        isFalse,
      );
    });
  });

  group('NoteDbHelper.shouldQuarantineCorruptDb & DeepLinkRoute', () {
    test('never quarantines DB when migrationStarted is true or on SQL syntax',
        () {
      expect(
        NoteDbHelper.shouldQuarantineCorruptDb(
          Exception('duplicate column name: isPinned'),
          migrationStarted: false,
        ),
        isFalse,
      );
      expect(
        NoteDbHelper.shouldQuarantineCorruptDb(
          Exception('file is not a database'),
          migrationStarted: true,
        ),
        isFalse,
      );
      expect(
        NoteDbHelper.shouldQuarantineCorruptDb(
          Exception('file is not a database (code 26 SQLITE_NOTADB)'),
          migrationStarted: false,
        ),
        isTrue,
      );
    });

    test('parses valid and invalid notecaller:// deep links', () {
      final createVoice = DeepLinkRoute.parse(
        Uri.parse('notecaller://create_note/voice'),
      );
      expect(createVoice.type, DeepLinkRouteType.createNote);
      expect(createVoice.initialAction, 'voice');

      final openNote = DeepLinkRoute.parse(
        Uri.parse('notecaller://note/open/abc-123'),
      );
      expect(openNote.type, DeepLinkRouteType.openNote);
      expect(openNote.noteId, 'abc-123');

      final callLink = DeepLinkRoute.parse(
        Uri.parse('notecaller://call/answer?alarmId=42'),
      );
      expect(callLink.type, DeepLinkRouteType.call);

      final invalidScheme = DeepLinkRoute.parse(
        Uri.parse('https://example.com/note/1'),
      );
      expect(invalidScheme.type, DeepLinkRouteType.invalid);
    });
  });
}
