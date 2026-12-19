import 'package:shared_preferences/shared_preferences.dart';
import 'package:clock_analog/services/privacy_service.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/deep_link_router.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

NoteModel _makeNote({
  required String id,
  required String title,
  required DateTime alarmTime,
  String? textContent,
  bool isEnabled = true,
  bool isPinned = false,
  List<int>? repeatDays,
  int alarmId = 1000,
}) {
  return NoteModel(
    id: id,
    title: title,
    textContent: textContent,
    contactId: 'assistant',
    contactName: title,
    alarmTime: alarmTime,
    isEnabled: isEnabled,
    isPinned: isPinned,
    repeatDays: repeatDays,
    alarmId: alarmId,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.notecaller.app/privacy'), (call) async {
      if (call.method == 'getEnabled') return false;
      if (call.method == 'getWidgetPrivacyMode') return 'full';
      return null;
    });
  });
  test('restricted snapshots do not persist note or contact content', () {
    final now = DateTime(2026, 12, 1);
    final notes = [
      _makeNote(
          id: 'safe-id',
          title: 'Visible title',
          textContent: 'Secret body',
          alarmTime: now.add(const Duration(hours: 1)))
    ];
    final titleOnly = HomeWidgetSyncHelper.buildSnapshotObject(notes, now,
        privacyMode: WidgetPrivacyMode.titleOnly);
    final active = (titleOnly['active'] as List).single as Map;
    expect(active['title'], 'Visible title');
    expect(active.containsKey('textPreview'), isFalse);
    expect(active.containsKey('contactName'), isFalse);
    final hidden = HomeWidgetSyncHelper.buildSnapshotObject(notes, now,
        privacyMode: WidgetPrivacyMode.hidden);
    expect(hidden['active'], isEmpty);
    expect(hidden['past'], isEmpty);
    expect(jsonEncode(hidden), isNot(contains('Visible title')));
  });

  test('Android home widget layouts use RemoteViews-compatible views', () {
    const layouts = [
      'widget_scroll_grid',
      'widget_scroll_grid_alt1',
      'widget_scroll_grid_alt2',
      'widget_scroll_grid_alt3',
      'widget_list_item',
      'widget_initial',
      'widget_layout',
      'widget_layout_grid',
      'widget_layout_small',
      'widget_layout_grid_small',
    ];
    const supportedViews = {
      'GridView',
      'FrameLayout',
      'ImageView',
      'LinearLayout',
      'TextView',
      // Resolved by LayoutInflater before Android checks the resulting views.
      'merge',
      'include',
    };
    final comment = RegExp(r'<!--[\s\S]*?-->');
    final openingTag = RegExp(r'<([A-Za-z][\w.]*)\b');
    final includes = RegExp(r'<include\s+layout="@layout/(\w+)"');
    final checked = <String>{};
    void checkLayout(String layout) {
      if (!checked.add(layout)) return;
      final xml = File('android/app/src/main/res/layout/$layout.xml')
          .readAsStringSync()
          .replaceAll(comment, '');
      final tags = openingTag.allMatches(xml).map((match) => match.group(1)!);
      expect(tags.toSet().difference(supportedViews), isEmpty, reason: layout);
      for (final child in includes.allMatches(xml)) {
        checkLayout(child.group(1)!);
      }
    }

    for (final layout in layouts) {
      checkLayout(layout);
    }
    for (final alt in ['widget_scroll_grid_alt1', 'widget_scroll_grid_alt2', 'widget_scroll_grid_alt3']) {
      final xml = File('android/app/src/main/res/layout/$alt.xml').readAsStringSync();
      expect(xml, contains('widget_grid_empty'), reason: alt);
      expect(xml, contains('widget_notes_grid'), reason: alt);
      expect(xml, contains('paddingBottom="54dp"'), reason: alt);
      expect(xml, contains('verticalSpacing="6dp"'), reason: alt);
    }
  });

  group('HomeWidgetSyncHelper v2 bounded snapshot', () {
    final baseNow = DateTime(2026, 11, 23, 20, 0);

    test('native timeout sends the snapshot through the widget plugin',
        () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel('home_widget');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'getWidgetData') return 0;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final helper = HomeWidgetSyncHelper(
        channelTimeout: const Duration(milliseconds: 50),
        nativeSyncOverride: (_) => Completer<bool>().future,
        nowProvider: () => baseNow,
      );
      await helper.scheduleUpdate(
          () => [
                _makeNote(
                    id: '1',
                    title: 'Widget recovery',
                    alarmTime: baseNow.add(const Duration(hours: 1))),
              ],
          null,
          true);
      expect(
          calls.any(
              (call) => call.arguments.toString().contains('Widget recovery')),
          isTrue);
      expect(calls[calls.length - 2].arguments.toString(),
          contains('widget_revision'));
      expect(calls.last.method, 'updateWidget');
      expect(calls.last.arguments.toString(),
          contains('com.notecaller.app.HomeNoteWidgetProvider'));
    });

    test('keeps enabled notification reminders in Active with delivery mode',
        () {
      final notification = _makeNote(
        id: 'notification',
        title: 'Notification reminder',
        alarmTime: baseNow.add(const Duration(hours: 1)),
      ).copyWith(deliveryMode: NoteDeliveryMode.notification);
      final disabled = notification.copyWith(id: 'disabled', isEnabled: false);

      final snapshot = HomeWidgetSyncHelper.buildSnapshotObject(
          [notification, disabled], baseNow);

      final active = (snapshot['active'] as List).single as Map;
      final past = (snapshot['past'] as List).single as Map;
      expect(active['id'], 'notification');
      expect(active['deliveryMode'], 'notification');
      expect(past['id'], 'disabled');
      expect(past['deliveryMode'], 'notification');
    });

    test(
      'splits active (soonest-first) and past (newest-first) with pinned priority without losing items beyond 25',
      () {
        final notes = <NoteModel>[];

        // 40 active future notes (including 1 pinned far in the future)
        for (var i = 0; i < 39; i++) {
          notes.add(
            _makeNote(
              id: 'active_$i',
              title: 'Active $i',
              alarmTime: baseNow.add(Duration(minutes: (39 - i) * 5)),
              alarmId: 1000 + i,
            ),
          );
        }
        notes.add(
          _makeNote(
            id: 'active_pinned',
            title: 'Pinned Active',
            alarmTime: baseNow.add(const Duration(days: 30)),
            isPinned: true,
            alarmId: 1999,
          ),
        );

        // 40 past / disabled notes (including 1 pinned old note)
        for (var i = 0; i < 39; i++) {
          notes.add(
            _makeNote(
              id: 'past_$i',
              title: 'Past $i',
              alarmTime: baseNow.subtract(Duration(hours: 40 - i)),
              isEnabled: false,
              alarmId: 2000 + i,
            ),
          );
        }
        notes.add(
          _makeNote(
            id: 'past_pinned',
            title: 'Pinned Past',
            alarmTime: baseNow.subtract(const Duration(days: 60)),
            isEnabled: false,
            isPinned: true,
            alarmId: 2999,
          ),
        );

        // 1 daily repeating note whose original alarmTime is in the past -> still Active!
        notes.add(
          _makeNote(
            id: 'daily_repeat',
            title: 'Daily Repeat',
            alarmTime: baseNow.subtract(const Duration(days: 5)).add(
                  const Duration(minutes: 8),
                ),
            repeatDays: const [RepeatUtils.dailySentinel],
            alarmId: 3000,
          ),
        );

        final snapshot =
            HomeWidgetSyncHelper.buildSnapshotObject(notes, baseNow);
        expect(snapshot['v'], HomeWidgetSyncHelper.snapshotSchemaVersion);

        final active =
            (snapshot['active'] as List<dynamic>).cast<Map<String, dynamic>>();
        final past =
            (snapshot['past'] as List<dynamic>).cast<Map<String, dynamic>>();

        expect(active.length, 41);
        expect(past.length, 40);

        // Pinned active comes first, then soonest upcoming (active_38 at +5m, daily_repeat at +10m)
        expect(active[0]['id'], 'active_pinned');
        expect(active[1]['id'], 'active_38');
        expect(active[2]['id'], 'daily_repeat');
        expect(active[1]['alarmEpochMs'], isA<int>());
        expect(
          (active[1]['alarmEpochMs'] as int) <
              (active[2]['alarmEpochMs'] as int),
          isTrue,
        );

        // Pinned past comes first, then NEWEST past note first (past_38 at -1h, then past_37 at -2h)
        expect(past[0]['id'], 'past_pinned');
        expect(past[1]['id'], 'past_38');
        expect(past[2]['id'], 'past_37');
        expect(
          (past[1]['alarmEpochMs'] as int) > (past[2]['alarmEpochMs'] as int),
          isTrue,
        );
      },
    );

    test(
      'truncates oversized title/preview and collapses newlines to keep payload lightweight',
      () {
        final giantNote = _makeNote(
          id: 'giant',
          title: 'A' * 300,
          textContent: 'Satir1\n\n  Satir2  \t ' * 40,
          alarmTime: baseNow.add(const Duration(hours: 1)),
        );

        final snapshot = HomeWidgetSyncHelper.buildSnapshotObject(
          [giantNote],
          baseNow,
        );
        final item = (snapshot['active'] as List<dynamic>).single
            as Map<String, dynamic>;

        expect(
          (item['title'] as String).length,
          lessThanOrEqualTo(HomeWidgetSyncHelper.maxWidgetTitleLength),
        );
        expect(
          (item['textPreview'] as String).length,
          lessThanOrEqualTo(HomeWidgetSyncHelper.maxWidgetPreviewLength),
        );
        expect((item['textPreview'] as String).contains('\n'), isFalse);

        // Per-note color metadata is serialized cleanly for Android RemoteViews tinting
        final coloredNote = giantNote.copyWith(
          colorPalette: 'indigo',
          titleColorPalette: 'rose',
        );
        final coloredSnapshot = HomeWidgetSyncHelper.buildSnapshotObject(
          [coloredNote],
          baseNow,
        );
        final coloredItem = (coloredSnapshot['active'] as List<dynamic>).single
            as Map<String, dynamic>;
        expect(coloredItem['colorPalette'], 'indigo');
        expect(coloredItem['hasCustomColor'], 1);
        expect(coloredItem['accentColor'], isA<int>());
        expect(coloredItem['textColor'], isA<int>());
        expect(coloredItem['titleColor'], isA<int>());
        expect(coloredItem['titleColor'], isNot(0));
        expect(coloredItem['titleColor'], isNot(coloredItem['textColor']));
        final legacyColoredSnapshot = HomeWidgetSyncHelper.buildSnapshotObject(
          [giantNote.copyWith(colorPalette: 'indigo')],
          baseNow,
        );
        final legacyColoredItem =
            (legacyColoredSnapshot['active'] as List).single as Map;
        expect(legacyColoredItem['titleColor'], legacyColoredItem['textColor']);
      },
    );

    test(
      'deduplicates identical snapshots, honors force=true, and retries after sync failure',
      () async {
        final sentPayloads = <Map<String, dynamic>>[];
        var shouldFail = false;

        final helper = HomeWidgetSyncHelper(
          nowProvider: () => baseNow,
          nativeSyncOverride: (payload) async {
            if (shouldFail) {
              throw StateError('transient binder error');
            }
            sentPayloads.add(payload);
            return true;
          },
        );

        final note = _makeNote(
          id: 'n1',
          title: 'Ilac',
          alarmTime: baseNow.add(const Duration(hours: 1)),
        );

        await helper.scheduleUpdate(() => [note]);
        expect(sentPayloads.length, 1);

        final decodedV2 = jsonDecode(
          sentPayloads.first['widget_snapshot_v2'] as String,
        ) as Map<String, dynamic>;
        expect((decodedV2['active'] as List).length, 1);

        // Identical snapshot with force=false is deduplicated
        await helper.scheduleUpdate(() => [note]);
        expect(sentPayloads.length, 1);

        // force=true pushes again
        await helper.scheduleUpdate(() => [note], null, true);
        expect(sentPayloads.length, 2);

        // Transient failure clears cache so the next identical update retries cleanly
        shouldFail = true;
        await helper.scheduleUpdate(() => [note], null, true);
        expect(sentPayloads.length, 2);

        shouldFail = false;
        await helper.scheduleUpdate(() => [note]);
        expect(sentPayloads.length, 3);
      },
    );

    test('a save during an in-flight write uses the newest provider', () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      final sizes = <int>[];
      final helper = HomeWidgetSyncHelper(
        nowProvider: () => baseNow,
        nativeSyncOverride: (payload) async {
          final snapshot =
              jsonDecode(payload['widget_snapshot_v2'] as String) as Map;
          sizes.add((snapshot['active'] as List).length);
          if (sizes.length == 1) {
            started.complete();
            await gate.future;
          }
          return true;
        },
      );
      final first = helper.scheduleUpdate(() => []);
      await started.future;
      final saved = helper.scheduleUpdate(() => [
            _makeNote(
                id: 'live',
                title: 'Fresh',
                alarmTime: baseNow.add(const Duration(hours: 1))),
          ]);
      gate.complete();
      await Future.wait([first, saved]);
      expect(sizes, [0, 1]);
    });

    test('coalesces burst updates so final state always reaches the widget',
        () async {
      final sentTitles = <String>[];
      final firstWriteGate = Completer<void>();
      var callCount = 0;

      final helper = HomeWidgetSyncHelper(
        nowProvider: () => baseNow,
        nativeSyncOverride: (payload) async {
          callCount++;
          if (callCount == 1) {
            await firstWriteGate.future;
          }
          sentTitles.add(payload['title'] as String);
          return true;
        },
      );

      var currentNotes = [
        _makeNote(
          id: '1',
          title: 'Version 1',
          alarmTime: baseNow.add(const Duration(hours: 1)),
        ),
      ];

      final firstFuture = helper.scheduleUpdate(() => currentNotes);

      // Rapid burst while first sync is still in flight
      for (var v = 2; v <= 10; v++) {
        currentNotes = [
          _makeNote(
            id: '1',
            title: 'Version $v',
            alarmTime: baseNow.add(const Duration(hours: 1)),
          ),
        ];
        unawaited(helper.scheduleUpdate(() => currentNotes));
      }

      firstWriteGate.complete();
      await firstFuture;

      expect(sentTitles.first, 'Version 1');
      expect(sentTitles.last, 'Version 10');
      expect(sentTitles.length, 2);
    });

    test('parses widget empty-state open_app deep link cleanly', () {
      final route = DeepLinkRoute.parse(Uri.parse('notecaller://open_app'));
      expect(route.type, DeepLinkRouteType.openApp);
    });

    test('AndroidManifest keeps MIUI queries and removes restricted permissions', () {
      final manifest =
          File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('miui.intent.action.APP_PERM_EDITOR'));
      expect(manifest, contains('com.miui.powerkeeper'));
      expect(
        manifest,
        contains('REQUEST_IGNORE_BATTERY_OPTIMIZATIONS" tools:node="remove"'),
      );
      expect(
        manifest,
        contains('SYSTEM_ALERT_WINDOW" tools:node="remove"'),
      );
      expect(
        manifest,
        contains('USE_EXACT_ALARM" tools:node="remove"'),
      );
    });
  });
}
