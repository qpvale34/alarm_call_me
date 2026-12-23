import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/privacy_service.dart';
import 'package:clock_analog/utils/bounded_selection.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';

typedef NativeWidgetSyncCallback = Future<bool> Function(
  Map<String, dynamic> payload,
);

class HomeWidgetSyncHelper {
  HomeWidgetSyncHelper({
    Duration channelTimeout = const Duration(seconds: 5),
    NativeWidgetSyncCallback? nativeSyncOverride,
    DateTime Function()? nowProvider,
  })  : _channelTimeout = channelTimeout,
        _nativeSyncOverride = nativeSyncOverride,
        _nowProvider = nowProvider ?? DateTime.now;

  static const MethodChannel _nativeWidgetChannel =
      MethodChannel('com.notecaller.app/widget');

  static const int snapshotSchemaVersion = 2;
  static const int maxActiveWidgetItems = 25;
  static const int maxPastWidgetItems = 25;
  static const int maxWidgetTitleLength = 120;
  static const int maxWidgetPreviewLength = 100;

  final Duration _channelTimeout;
  final NativeWidgetSyncCallback? _nativeSyncOverride;
  final DateTime Function() _nowProvider;
  String? _lastWidgetJson;
  String? _lastWidgetTitle;
  String? _lastWidgetContent;
  String? _lastWidgetLocale;
  Future<void>? _widgetUpdateDrain;
  bool _widgetUpdatePending = false;
  bool _forceNextWrite = false;
  BuildContext? _pendingWidgetContext;
  int _revisionCounter = 0;

  static DateTime? effectiveAlarmTime(NoteModel note, DateTime now) {
    final scheduledTime = RepeatUtils.nextOccurrence(
      note.alarmTime,
      note.repeatDays,
      now: now,
      monthlyDay: note.monthlyDay,
    );
    final snoozeTime =
        note.snoozeUntil?.isAfter(now) == true ? note.snoozeUntil : null;
    if (snoozeTime != null &&
        (scheduledTime == null || snoozeTime.isBefore(scheduledTime))) {
      return snoozeTime;
    }
    return scheduledTime;
  }

  /// Builds the bounded, pre-split v2 snapshot JSON consumed by the Android widget.
  /// Keeps SharedPreferences XML (<15 KB) and Binder IPC payloads tiny regardless
  /// of total SQLite database size (e.g. hundreds of alarm or imported Keep notes).
  static Map<String, dynamic> buildSnapshotObject(
    List<NoteModel> notes,
    DateTime now, {
    int maxActive = maxActiveWidgetItems,
    int maxPast = maxPastWidgetItems,
    WidgetPrivacyMode privacyMode = WidgetPrivacyMode.full,
  }) {
    if (privacyMode == WidgetPrivacyMode.hidden) {
      return {
        'v': snapshotSchemaVersion,
        'active': <dynamic>[],
        'past': <dynamic>[]
      };
    }
    final effectiveTimes = <String, DateTime?>{
      for (final note in notes) note.id: effectiveAlarmTime(note, now),
    };

    final activeNotes = boundedSorted(
        notes.where((note) =>
            note.isEnabled &&
            effectiveTimes[note.id] != null &&
            note.alarmSyncState != AlarmSyncState.pendingDelete),
        maxActive, (a, b) {
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      final aTime = effectiveTimes[a.id] ?? a.alarmTime;
      final bTime = effectiveTimes[b.id] ?? b.alarmTime;
      return aTime.compareTo(bTime);
    });

    final pastNotes = boundedSorted(
        notes.where((note) {
          if (note.alarmSyncState == AlarmSyncState.pendingDelete) return false;
          if (note.isRepeating) return false;
          final isExpired = effectiveTimes[note.id] == null;
          return !note.isEnabled || isExpired;
        }),
        maxPast,
        (a, b) {
          if (a.isPinned != b.isPinned) {
            return a.isPinned ? -1 : 1;
          }
          return b.alarmTime.compareTo(a.alarmTime);
        });

    final activeItems = activeNotes
        .take(maxActive)
        .map(
          (note) => _toWidgetItem(
            note,
            effectiveTime: effectiveTimes[note.id],
          ),
        )
        .toList(growable: false);

    final pastItems = pastNotes
        .take(maxPast)
        .map(
          (note) => _toWidgetItem(
            note,
            effectiveTime: null,
          ),
        )
        .toList(growable: false);

    if (privacyMode == WidgetPrivacyMode.titleOnly) {
      for (final item in [...activeItems, ...pastItems]) {
        item.removeWhere((key, _) => !const {
              'id',
              'title',
              'alarmTime',
              'alarmEpochMs',
              'isEnabled',
              'isRepeating',
              'isPinned',
              'titleColor',
              'textColor',
            }.contains(key));
      }
    }
    return <String, dynamic>{
      'v': snapshotSchemaVersion,
      'active': activeItems,
      'past': pastItems,
    };
  }

  Future<void> scheduleUpdate(
    List<NoteModel> Function() notesProvider, [
    BuildContext? context,
    bool force = false,
  ]) {
    _widgetUpdatePending = true;
    _forceNextWrite = _forceNextWrite || force;
    _pendingWidgetContext = context ?? _pendingWidgetContext;

    return _widgetUpdateDrain ??=
        _drainWidgetUpdates(notesProvider).whenComplete(() {
      _widgetUpdateDrain = null;
      if (_widgetUpdatePending) {
        scheduleUpdate(notesProvider, _pendingWidgetContext, _forceNextWrite);
      }
    });
  }

  Future<void> _drainWidgetUpdates(
    List<NoteModel> Function() notesProvider,
  ) async {
    while (_widgetUpdatePending) {
      _widgetUpdatePending = false;
      final force = _forceNextWrite;
      _forceNextWrite = false;
      final context = _pendingWidgetContext;
      _pendingWidgetContext = null;
      await _writeHomeWidget(notesProvider(), context, force);
    }
  }

  String _resolveFallbackLocale() {
    final candidate =
        (_lastWidgetLocale ?? PlatformDispatcher.instance.locale.languageCode)
            .toLowerCase();
    if (candidate == 'en' || candidate == 'ar') {
      return candidate;
    }
    return 'tr';
  }

  Future<void> _saveStringWithTimeout(String key, String value) {
    return HomeWidget.saveWidgetData<String>(key, value)
        .timeout(_channelTimeout);
  }

  Future<void> _writeHomeWidget(
    List<NoteModel> notes, [
    BuildContext? context,
    bool force = false,
  ]) async {
    final span = PerformanceTrace.start('widget_refresh');
    try {
      final now = _nowProvider();
      final privacy = PrivacyService.instance;
      if (!privacy.ready) await privacy.initialize();
      final prepareSpan = PerformanceTrace.start('widget_snapshot_prepare');
      final snapshotObject =
          buildSnapshotObject(notes, now, privacyMode: privacy.widgetMode);
      final snapshotJson = jsonEncode(snapshotObject);
      prepareSpan.end();

      String? locale;
      if (context != null && context.mounted) {
        try {
          locale = context.locale.languageCode;
        } catch (_) {
          locale = null;
        }
      }
      final resolvedLocale = locale ?? _resolveFallbackLocale();

      final activeList = snapshotObject['active'] as List<dynamic>;
      final pastList = snapshotObject['past'] as List<dynamic>;
      final headerItem = activeList.isNotEmpty
          ? activeList.first as Map<String, dynamic>
          : (pastList.isNotEmpty
              ? pastList.first as Map<String, dynamic>
              : null);

      final widgetTitle = privacy.widgetMode == WidgetPrivacyMode.hidden
          ? ''
          : headerItem != null
              ? ((headerItem['title'] as String?)?.isNotEmpty == true
                  ? headerItem['title'] as String
                  : (headerItem['contactName'] as String? ??
                      _defaultUntitledText(resolvedLocale)))
              : trOrFallback('note.noNotesWidgetTitle', 'Not Yok');
      final widgetContent = privacy.widgetMode != WidgetPrivacyMode.full
          ? ''
          : headerItem != null
              ? ((headerItem['textPreview'] as String?)?.isNotEmpty == true
                  ? headerItem['textPreview'] as String
                  : _defaultMediaText(resolvedLocale))
              : trOrFallback(
                  'note.noNotesWidgetSubtitle',
                  'Henüz planlanmış notunuz bulunmuyor',
                );

      final changed = force ||
          snapshotJson != _lastWidgetJson ||
          widgetTitle != _lastWidgetTitle ||
          widgetContent != _lastWidgetContent ||
          resolvedLocale != _lastWidgetLocale;
      if (!changed) {
        return;
      }

      final passedText = _defaultPassedText(resolvedLocale);
      final untitledText = _defaultUntitledText(resolvedLocale);
      final mediaNoteText = _defaultMediaText(resolvedLocale);
      _revisionCounter++;
      final revision = now.millisecondsSinceEpoch + _revisionCounter;

      final payload = <String, dynamic>{
        'widget_snapshot_v2': snapshotJson,
        'app_locale': resolvedLocale,
        'text_passed': passedText,
        'text_untitled': untitledText,
        'text_media_note': mediaNoteText,
        'title': widgetTitle,
        'content': widgetContent,
        'widget_revision': revision,
      };

      bool syncedAtomically = false;
      final nativeSyncOverride = _nativeSyncOverride;
      try {
        syncedAtomically = nativeSyncOverride != null
            ? await nativeSyncOverride(payload).timeout(_channelTimeout)
            : (await _nativeWidgetChannel
                    .invokeMethod<bool>('syncWidgetSnapshot', payload)
                    .timeout(_channelTimeout)) ??
                false;
      } on TimeoutException {
        AppLogger.log('Widget sync timed out; sending a provider update.');
      } on MissingPluginException {
        syncedAtomically = false;
      } on PlatformException catch (e) {
        AppLogger.log('Widget sync failed ($e); sending a provider update.');
      }

      if (!syncedAtomically) {
        await _writeLegacyFallback(payload);
      }

      _lastWidgetJson = snapshotJson;
      _lastWidgetTitle = widgetTitle;
      _lastWidgetContent = widgetContent;
      _lastWidgetLocale = resolvedLocale;
    } catch (e) {
      _lastWidgetJson = null;
      _lastWidgetTitle = null;
      _lastWidgetContent = null;
      _lastWidgetLocale = null;
      AppLogger.log('Error updating HomeWidget: $e');
    } finally {
      span.end();
    }
  }

  Future<void> _writeLegacyFallback(Map<String, dynamic> payload) async {
    await _saveStringWithTimeout(
      'widget_snapshot_v2',
      payload['widget_snapshot_v2'] as String,
    );
    await _saveStringWithTimeout(
      'app_locale',
      payload['app_locale'] as String,
    );
    await _saveStringWithTimeout(
      'text_passed',
      payload['text_passed'] as String,
    );
    await _saveStringWithTimeout(
      'text_untitled',
      payload['text_untitled'] as String,
    );
    await _saveStringWithTimeout(
      'text_media_note',
      payload['text_media_note'] as String,
    );
    await _saveStringWithTimeout('title', payload['title'] as String);
    await _saveStringWithTimeout('content', payload['content'] as String);
    await HomeWidget.updateWidget(
      name: 'HomeNoteWidgetProvider',
      qualifiedAndroidName: 'com.notecaller.app.HomeNoteWidgetProvider',
      iOSName: 'HomeNoteWidget',
    ).timeout(_channelTimeout);
  }

  static Map<String, dynamic> _toWidgetItem(
    NoteModel note, {
    DateTime? effectiveTime,
  }) {
    final resolvedTime = effectiveTime ?? note.alarmTime;
    final hasCustomColor =
        note.colorPalette != null && note.colorPalette!.trim().isNotEmpty;
    final resolvedPalette = hasCustomColor
        ? NoteTextColorPalette.fromStorage(note.colorPalette)
        : VoiceCustomizationService().current.noteTextColorPalette;
    return <String, dynamic>{
      'id': note.id,
      'title': _truncate(note.title.trim(), maxWidgetTitleLength),
      'contactName': _truncate(note.contactName.trim(), maxWidgetTitleLength),
      'textPreview': _truncate(
        buildWidgetPreview(note),
        maxWidgetPreviewLength,
      ),
      'alarmTime': resolvedTime.toIso8601String(),
      'alarmEpochMs': resolvedTime.millisecondsSinceEpoch,
      'isEnabled': note.isEnabled ? 1 : 0,
      'deliveryMode': note.deliveryMode.name,
      'isRepeating': note.isRepeating ? 1 : 0,
      'isPinned': note.isPinned ? 1 : 0,
      'hasText': note.hasText ? 1 : 0,
      'hasVoice': note.hasVoice ? 1 : 0,
      'hasAudio': note.hasAudioFile ? 1 : 0,
      'hasImage': note.hasImages ? 1 : 0,
      'hasVideo': note.hasVideos ? 1 : 0,
      'hasLink': note.hasLinks ? 1 : 0,
      'hasRingtone':
          note.ringtonePath != null && note.ringtonePath!.isNotEmpty ? 1 : 0,
      'colorPalette': resolvedPalette.storageValue,
      'hasCustomColor': hasCustomColor ? 1 : 0,
      'accentColor': resolvedPalette.lightAccent.toARGB32(),
      'textColor': resolvedPalette.lightText.toARGB32(),
      'titleColor': note.titleColorPalette?.trim().isNotEmpty == true
          ? NoteTextColorPalette.fromStorage(note.titleColorPalette)
              .lightText
              .toARGB32()
          : (hasCustomColor ? resolvedPalette.lightText.toARGB32() : 0),
    };
  }

  static String buildWidgetPreview(NoteModel note) {
    final rawText = note.textContent?.trim();
    if (rawText == null || rawText.isEmpty) {
      return trOrFallback('note.mediaNotePreview', 'Sesli/Medya notu');
    }
    final singleLine = rawText.replaceAll(RegExp(r'\s+'), ' ').trim();
    return _truncate(singleLine, maxWidgetPreviewLength);
  }

  static String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) {
      return value;
    }
    return '${value.substring(0, maxLength - 1).trimRight()}…';
  }

  static String _defaultPassedText(String locale) {
    if (locale == 'en') return 'Passed';
    if (locale == 'ar') return 'مضى';
    return 'Geçti';
  }

  static String _defaultUntitledText(String locale) {
    if (locale == 'en') return 'Untitled';
    if (locale == 'ar') return 'بدون عنوان';
    return 'Başlıksız';
  }

  static String _defaultMediaText(String locale) {
    if (locale == 'en') return 'Media Note';
    if (locale == 'ar') return 'ملاحظة وسائط';
    return 'Medya Notu';
  }
}
