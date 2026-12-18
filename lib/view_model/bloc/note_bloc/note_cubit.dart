import 'dart:async';
import 'dart:convert';

import 'package:alarm/alarm.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/trashed_note.dart';
import 'package:clock_analog/services/trash_preferences.dart';
import 'package:clock_analog/services/alarm_health_service.dart';
import 'package:clock_analog/services/alarm_minute_conflict.dart';
import 'package:clock_analog/model/template_contact.dart';
import 'package:clock_analog/services/alarm_coordinator.dart';
import 'package:clock_analog/services/home_widget_sync_helper.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'note_states.dart';

class NoteCubit extends Cubit<NoteState> {
  NoteCubit({
    NoteDbHelper? dbHelper,
    AlarmCoordinator? alarmCoordinator,
    HomeWidgetSyncHelper? widgetSyncHelper,
    TrashPreferences? trashPreferences,
  })  : _dbHelper = dbHelper ?? NoteDbHelper(),
        _alarmCoordinator = alarmCoordinator ?? const AlarmCoordinator(),
        _widgetSyncHelper = widgetSyncHelper ?? HomeWidgetSyncHelper(),
        _trashPreferences = trashPreferences ?? TrashPreferences(),
        super(NoteInitial());

  final NoteDbHelper _dbHelper;
  final Uuid _uuid = const Uuid();
  final AlarmCoordinator _alarmCoordinator;
  final HomeWidgetSyncHelper _widgetSyncHelper;
  final TrashPreferences _trashPreferences;
  final Map<String, Future<void>> _mutationTails = {};
  final Set<String> _trashedIds = {};
  final Set<String> _deletedIds = {};
  Future<List<NoteModel>>? _notesRead;
  int _notesReadRevision = 0;
  Future<void>? _reloadInFlight;
  Map<String, int> _manualOrderIndex = {};

  Future<T> _mutate<T>(String id, Future<T> Function() action) {
    final previous = _mutationTails[id] ?? Future<void>.value();
    final result = previous.then((_) => action());
    final tail =
        result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    _mutationTails[id] = tail;
    unawaited(tail.then((_) {
      if (identical(_mutationTails[id], tail)) _mutationTails.remove(id);
    }));
    return result;
  }

  // Reserve synchronously before SQLite yields, including concurrent creates.
  final _writingSchedules = <NoteModel>[];

  Future<NoteModel?> _writeSchedule(
    NoteModel requested,
    Future<bool> Function(NoteModel) write, {
    bool snoozeOnly = false,
  }) async {
    if (!_alarmIdsHydrated) await _hydrateSchedules();
    // Reserve before awaiting the write, so simultaneous saves see one another.
    final conflict = hasAlarmMinuteConflict(
      requested,
      _notes.followedBy(_writingSchedules),
      now: DateTime.now(),
      snoozeOnly: snoozeOnly,
    );
    final note = !conflict
        ? requested
        : snoozeOnly
            ? requested.copyWith(snoozeAsNotification: true)
            : requested.copyWith(deliveryMode: NoteDeliveryMode.notification);
    _writingSchedules.add(note);
    try {
      if (!await write(note)) return null;
      _publishNote(note, notificationFallback: conflict);
      return note;
    } finally {
      _writingSchedules.remove(note);
    }
  }

  Future<List<NoteModel>> _readNotes() {
    if (_notesRead != null) return _notesRead!;
    _notesReadRevision = _listCacheKey;
    return _notesRead =
        PerformanceTrace.measure('db_read_notes', () => _dbHelper.getAll())
            .whenComplete(() => _notesRead = null);
  }

  void _applyReadSnapshot(List<NoteModel> loaded, int readRevision) {
    if (readRevision == _listCacheKey) {
      _notes = loaded;
      _deletedIds.removeAll(loaded.map((note) => note.id));
    } else {
      // Late reads cannot undo an edit or resurrect a deleted note.
      _notes = {
        for (final note in loaded)
          if (!_deletedIds.contains(note.id)) note.id: note,
        for (final note in _notes)
          if (!_deletedIds.contains(note.id)) note.id: note,
      }.values.toList();
    }
  }

  void _setManualOrder(List<String> ids) {
    _manualOrderIndex = {for (var i = 0; i < ids.length; i++) ids[i]: i};
  }

  List<NoteModel> _notes = [];
  Future<void> _orderWrite = Future<void>.value();

  Future<void> reorderNotes(String sourceId, String targetId) async {
    final ids = [...activeNotes, ...pastNotes].map((note) => note.id).toList();
    if (sourceId == targetId ||
        !ids.contains(sourceId) ||
        !ids.contains(targetId)) {
      return;
    }
    ids.remove(sourceId);
    ids.insert(ids.indexOf(targetId), sourceId);
    _setManualOrder(ids);
    _invalidateListCache();
    emit(NoteLoaded(_notes, listVersion: _listCacheKey));
    final snapshot = List<String>.of(ids);
    _orderWrite = _orderWrite.catchError((Object _) {}).then((_) async {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList('note_manual_order', snapshot);
    });
    await _orderWrite;
  }

  int? _compareManualOrder(NoteModel a, NoteModel b) {
    final ai = _manualOrderIndex[a.id];
    final bi = _manualOrderIndex[b.id];
    if (ai == null && bi == null) return null;
    if (ai == null) return 1;
    if (bi == null) return -1;
    return ai.compareTo(bi);
  }

  List<NoteModel> get notes => _notes;
  bool get hasLoadedNotes => _hasLoadedNotes;

  List<NoteModel>? _cachedActiveNotes;
  List<NoteModel>? _cachedPastNotes;
  int _listCacheKey = 0;
  bool _alarmIdsHydrated = false;
  bool _hasLoadedNotes = false;
  final Set<int> _reservedAlarmIds = <int>{};

  List<NoteModel> get activeNotes {
    _cachedActiveNotes ??= _computeActiveNotes(_notes);
    return _cachedActiveNotes!;
  }

  List<NoteModel> get pastNotes {
    _cachedPastNotes ??= _computePastNotes(_notes);
    return _cachedPastNotes!;
  }

  void _invalidateListCache() {
    _listCacheKey++;
    _cachedActiveNotes = null;
    _cachedPastNotes = null;
  }

  /// Load all notes from database.
  Future<void> loadNotes({bool showLoading = true}) async {
    final span = PerformanceTrace.start('load_notes');
    if (showLoading) {
      emit(NoteLoading());
    }
    try {
      await _reloadNotesFromDb();
    } catch (e) {
      emit(NoteError('Notlar yüklenirken hata oluştu: $e'));
    } finally {
      span.end();
    }
  }

  Future<void> _reloadNotesFromDb() => _reloadInFlight ??=
      _reloadNotesOnce().whenComplete(() => _reloadInFlight = null);

  Future<void> _reloadNotesOnce() async {
    await _orderWrite;
    final preferences = await SharedPreferences.getInstance();
    _setManualOrder(preferences.getStringList('note_manual_order') ?? []);
    final read = _readNotes();
    final readRevision = _notesReadRevision;
    _applyReadSnapshot(await read, readRevision);
    _alarmIdsHydrated = true;
    _hasLoadedNotes = true;
    _invalidateListCache();
    if (!isClosed) {
      emit(NoteLoaded(_notes, listVersion: _listCacheKey));
    }
    unawaited(updateHomeWidget());
  }

  List<NoteModel> _computeActiveNotes(List<NoteModel> allNotes) {
    final now = DateTime.now();
    final occurrenceById = <String, DateTime?>{
      for (final note in allNotes)
        note.id: HomeWidgetSyncHelper.effectiveAlarmTime(note, now),
    };
    final active = allNotes
        .where((note) =>
            occurrenceById[note.id] != null &&
            (note.alarmSyncState != AlarmSyncState.pendingDelete ||
                note.alarmSyncError != null))
        .toList();

    active.sort((a, b) {
      final manual = _compareManualOrder(a, b);
      if (manual != null) return manual;
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      final aTime = occurrenceById[a.id] ?? a.alarmTime;
      final bTime = occurrenceById[b.id] ?? b.alarmTime;
      return aTime.compareTo(bTime);
    });
    return active;
  }

  List<NoteModel> _computePastNotes(List<NoteModel> allNotes) {
    final now = DateTime.now();
    final past = allNotes.where((note) {
      if (note.alarmSyncState == AlarmSyncState.pendingDelete &&
          note.alarmSyncError == null) {
        return false;
      }
      final isExpired =
          HomeWidgetSyncHelper.effectiveAlarmTime(note, now) == null;
      final isRepeating = note.isRepeating;
      if (isRepeating) return false;
      if (isExpired) return true;
      if (!note.isEnabled) return true;
      return false;
    }).toList();

    past.sort((a, b) {
      final manual = _compareManualOrder(a, b);
      if (manual != null) return manual;
      if (a.isPinned != b.isPinned) {
        return a.isPinned ? -1 : 1;
      }
      return b.alarmTime.compareTo(a.alarmTime);
    });
    return past;
  }

  /// Create a new note with alarm
  Future<NoteModel?> createNote({
    required String title,
    String? textContent,
    String? voiceNotePath,
    List<String>? voiceNotePaths,
    String? audioFilePath,
    List<String>? imagePaths,
    List<String>? videoPaths,
    List<String>? links,
    required String contactId,
    required String contactName,
    String? contactImagePath,
    String? notificationAvatarPath,
    required DateTime alarmTime,
    String? ringtonePath,
    List<int>? repeatDays,
    bool isPinned = false,
    NoteDeliveryMode deliveryMode = NoteDeliveryMode.call,
    int? monthlyDay,
    String? colorPalette,
    String? titleColorPalette,
    String? readerVoiceName,
    String? readerVoiceLocale,
  }) async {
    final span = PerformanceTrace.start(
      'note_save_to_ui_ack',
      arguments: {'operation': 'create'},
    );
    int? alarmId;
    try {
      alarmId = await _generateAlarmId();

      final requested = NoteModel(
        id: _uuid.v4(),
        title: title,
        textContent: textContent,
        voiceNotePath: voiceNotePath,
        voiceNotePaths: voiceNotePaths ?? const [],
        audioFilePath: audioFilePath,
        imagePaths: imagePaths,
        videoPaths: videoPaths,
        links: links,
        contactId: contactId,
        contactName: contactName,
        contactImagePath: contactImagePath,
        notificationAvatarPath: notificationAvatarPath,
        alarmTime: alarmTime,
        isEnabled: true,
        alarmId: alarmId,
        ringtonePath: ringtonePath,
        repeatDays: repeatDays,
        isPinned: isPinned,
        deliveryMode: deliveryMode,
        monthlyDay: monthlyDay,
        colorPalette: colorPalette,
        titleColorPalette: titleColorPalette,
        readerVoiceName: readerVoiceName,
        readerVoiceLocale: readerVoiceLocale,
        alarmSyncState: AlarmSyncState.pending,
        alarmSyncUpdatedAt: DateTime.now(),
      );

      final note = await _writeSchedule(requested, (resolved) async {
        await PerformanceTrace.measure(
            'db_write_note', () => _dbHelper.insert(resolved));
        return true;
      });
      if (note == null) return null;

      try {
        final operation = await _setAlarm(note, replaceExisting: false);
        final savedNote = await _completeOrTrackAlarmSync(note, operation);
        emit(NoteSaved(savedNote));
        return savedNote;
      } catch (error, stackTrace) {
        AppLogger.error(
            'Alarm scheduling failed after note creation', error, stackTrace);
        final failedNote = await _markAlarmError(note, error);
        emit(NoteError(
          trOrFallback('note.syncSaved',
              'Not kaydedildi ancak hatırlatma kurulamadı. Not listesinden yeniden deneyin.'),
        ));
        return failedNote;
      }
    } catch (e) {
      emit(NoteError('Not oluşturulurken hata oluştu: $e'));
      return null;
    } finally {
      if (alarmId != null) {
        _reservedAlarmIds.remove(alarmId);
      }
      span.end();
    }
  }

  /// Updates an existing note. The editor can acknowledge the SQLite write
  /// while alarm replacement continues in the same per-note mutation queue.
  Future<bool> updateNote(NoteModel note, {bool waitForAlarmSync = true}) {
    final persisted = waitForAlarmSync ? null : Completer<bool>();
    final operation = _mutate(note.id, () => _updateNote(note, persisted));
    return persisted == null
        ? operation
        : Future.any([persisted.future, operation]);
  }

  Future<bool> _updateNote(
    NoteModel note,
    Completer<bool>? persisted,
  ) async {
    final span = PerformanceTrace.start(
      'note_save_to_ui_ack',
      arguments: {'operation': 'update'},
    );
    try {
      final previousNote =
          _findLocalNote(note.id) ?? await _dbHelper.getById(note.id);
      if (previousNote == null || previousNote.isMarkedForDelete) {
        throw StateError('Güncellenecek not bulunamadı.');
      }

      // Keep existing alarms and snoozes when the OS payload is unchanged.
      // Notification-only alarms carry a snapshot of the note body.
      if (previousNote.alarmSyncState == AlarmSyncState.ready &&
          _sameAlarmDefinition(previousNote, note) &&
          previousNote.title == note.title &&
          previousNote.contactName == note.contactName &&
          previousNote.callerNotificationImagePath ==
              note.callerNotificationImagePath &&
          previousNote.ringtonePath == note.ringtonePath &&
          (note.deliveryMode == NoteDeliveryMode.call ||
              previousNote.textContent?.trim() == note.textContent?.trim())) {
        final saved = note.copyWith(
          updatedAt: DateTime.now(),
          alarmId: previousNote.alarmId,
          snoozeUntil: previousNote.snoozeUntil,
          snoozeAlarmId: previousNote.snoozeAlarmId,
          snoozeAsNotification: previousNote.snoozeAsNotification,
          snoozeDuration: previousNote.snoozeDuration,
          clearSnoozeUntil: previousNote.snoozeUntil == null,
          clearSnoozeAlarmId: previousNote.snoozeAlarmId == null,
          clearSnoozeDuration: previousNote.snoozeDuration == null,
          alarmSyncState: previousNote.alarmSyncState,
          alarmSyncUpdatedAt: previousNote.alarmSyncUpdatedAt,
          clearAlarmSyncError: true,
        );
        final updated = await PerformanceTrace.measure(
            'db_write_note', () => _dbHelper.update(saved));
        if (updated == 0) throw StateError('Güncellenecek not bulunamadı.');
        _publishNote(saved);
        if (!isClosed) emit(NoteSaved(saved));
        return true;
      }

      final now = DateTime.now();
      final requested = note.copyWith(
        alarmId: previousNote.alarmId,
        updatedAt: now,
        alarmSyncState: AlarmSyncState.pending,
        alarmSyncUpdatedAt: now,
        clearAlarmSyncError: true,
        clearSnoozeUntil: true,
        clearSnoozeAlarmId: true,
        clearSnoozeDuration: true,
      );
      final pendingNote = await _writeSchedule(requested, (resolved) async {
        final updated = await PerformanceTrace.measure(
            'db_write_note', () => _dbHelper.update(resolved));
        if (updated == 0) throw StateError('Güncellenecek not bulunamadı.');
        return true;
      });
      if (pendingNote == null) return false;
      if (persisted != null) {
        span.end();
        persisted.complete(true);
      }

      try {
        await PerformanceTrace.measure(
          'alarm_cancel',
          () => _alarmCoordinator.cancelNote(previousNote),
        );
        if (pendingNote.isEnabled) {
          final operation =
              await _setAlarm(pendingNote, replaceExisting: false);
          final savedNote =
              await _completeOrTrackAlarmSync(pendingNote, operation);
          if (!isClosed) emit(NoteSaved(savedNote));
        } else {
          final readyNote = await _markAlarmReady(pendingNote);
          if (!isClosed) emit(NoteSaved(readyNote));
        }
      } catch (error, stackTrace) {
        AppLogger.error(
            'Alarm scheduling failed after note update', error, stackTrace);
        await _markAlarmError(pendingNote, error);
        if (!isClosed) {
          emit(NoteError(
            trOrFallback('note.syncSaved',
                'Not kaydedildi ancak hatırlatma kurulamadı. Not listesinden yeniden deneyin.'),
          ));
        }
      }
      return true;
    } catch (e, stackTrace) {
      AppLogger.error('Note update failed', e, stackTrace);
      if (!isClosed) emit(NoteError('Not güncellenirken hata oluştu: $e'));
      return false;
    } finally {
      span.end();
    }
  }

  /// Lightweight persistence for interactive note content edits (such as
  /// toggling checklist items directly from a note card or active call screen).
  ///
  /// Updates only [textContent] and [updatedAt] in SQLite and memory without
  /// cancelling or rescheduling OS alarms or clearing an active snooze.
  Future<bool> updateNoteTextContent(
    String noteId,
    String newTextContent,
  ) =>
      _mutate(noteId, () => _updateNoteTextContent(noteId, newTextContent));

  Future<bool> _updateNoteTextContent(
    String noteId,
    String newTextContent,
  ) async {
    final existingIndex = _notes.indexWhere((n) => n.id == noteId);
    final existingNote = existingIndex == -1
        ? await _dbHelper.getById(noteId)
        : _notes[existingIndex];
    if (existingNote == null) return false;

    final updated = existingNote.copyWith(
      textContent: newTextContent.trim().isEmpty ? null : newTextContent,
      clearTextContent: newTextContent.trim().isEmpty,
      updatedAt: DateTime.now(),
    );

    try {
      await _dbHelper.update(updated);
      _publishNote(updated);
      unawaited(updateHomeWidget(null, true));
      return true;
    } catch (e, stackTrace) {
      AppLogger.error(
        'Failed to update interactive note content',
        e,
        stackTrace,
      );
      return false;
    }
  }

  /// Lightweight per-note color update (from NoteListContent card or quick picker).
  /// Updates only [colorPalette] and [updatedAt] in SQLite and memory without
  /// cancelling or rescheduling OS alarms or clearing an active snooze.
  Future<bool> updateNoteColorPalette(
    String noteId,
    String? colorPalette,
  ) =>
      _mutate(noteId, () => _updateNoteColorPalette(noteId, colorPalette));

  Future<bool> _updateNoteColorPalette(
    String noteId,
    String? colorPalette,
  ) async {
    final existingIndex = _notes.indexWhere((n) => n.id == noteId);
    final existingNote = existingIndex == -1
        ? await _dbHelper.getById(noteId)
        : _notes[existingIndex];
    if (existingNote == null) return false;
    final normalized = (colorPalette == null || colorPalette.trim().isEmpty)
        ? null
        : colorPalette.trim();
    final updated = existingNote.copyWith(
      colorPalette: normalized,
      clearColorPalette: normalized == null,
      updatedAt: DateTime.now(),
    );
    try {
      await _dbHelper.update(updated);
      _publishNote(updated);
      unawaited(updateHomeWidget(null, true));
      return true;
    } catch (e, stackTrace) {
      AppLogger.error('Failed to update note color palette', e, stackTrace);
      return false;
    }
  }

  /// Delete a note
  Future<bool> deleteNote(String id) => _mutate(
      id,
      () async =>
          _deleteNote(id, keepInTrash: await _trashPreferences.enabled));

  Future<bool> deleteNotePermanently(String id) =>
      _mutate(id, () => _deleteNote(id, keepInTrash: false));

  bool canUndoDeletion(String id) => _trashedIds.contains(id);

  Future<bool> _deleteNote(String id, {required bool keepInTrash}) async {
    NoteModel? pendingDeleteNote;
    try {
      final note = _findLocalNote(id) ?? await _dbHelper.getById(id);
      if (note == null) {
        throw StateError('Silinecek not bulunamadı.');
      }
      pendingDeleteNote = note.copyWith(
        alarmSyncState: AlarmSyncState.pendingDelete,
        alarmSyncUpdatedAt: DateTime.now(),
        clearAlarmSyncError: true,
      );
      final updated = await _dbHelper.updateAlarmState(pendingDeleteNote);
      if (updated == 0) throw StateError('Silinecek not bulunamadı.');
      _publishNote(pendingDeleteNote);

      await PerformanceTrace.measure(
        'alarm_cancel',
        () => _alarmCoordinator.cancelNote(note),
      );
      if (keepInTrash) {
        if (!await _dbHelper.moveToTrash(note)) {
          throw StateError('Trash transfer failed');
        }
        _trashedIds.add(id);
      } else {
        await _dbHelper.delete(id);
      }
      _deletedIds.add(id);

      _notes.removeWhere((n) => n.id == id);
      _invalidateListCache();
      emit(NoteLoaded(_notes, listVersion: _listCacheKey));
      unawaited(updateHomeWidget(null, false));
      emit(NoteDeleted(id));
      return true;
    } catch (e) {
      if (pendingDeleteNote != null) {
        await _markAlarmError(
          pendingDeleteNote.copyWith(
            alarmSyncState: AlarmSyncState.pendingDelete,
          ),
          e,
          state: AlarmSyncState.pendingDelete,
        );
      }
      emit(NoteError('Not silinirken hata oluştu: $e'));
      return false;
    }
  }

  Future<List<TrashedNote>> getTrashedNotes() async {
    await _dbHelper.pruneExpiredTrash();
    return _dbHelper.getTrash();
  }

  Future<int> permanentlyDeleteTrashedNote(String id) async {
    final count = await _dbHelper.deleteTrashEntry(id);
    _trashedIds.remove(id);
    return count;
  }

  Future<int> emptyTrash() async {
    final count = await _dbHelper.emptyTrash();
    _trashedIds.clear();
    return count;
  }

  Future<bool> restoreTrashedNote(String id) => _mutate(id, () async {
        if (!_hasLoadedNotes) await _reloadNotesFromDb();
        final entry = await _dbHelper.getTrashEntry(id);
        if (entry == null || !entry.expiresAt.isAfter(DateTime.now())) {
          return false;
        }
        final original = entry.note;
        final enabled = original.isEnabled &&
            (original.isRepeating ||
                original.alarmTime.isAfter(DateTime.now()));
        final alarmId = _notes.any((note) => note.alarmId == original.alarmId)
            ? await _generateAlarmId()
            : original.alarmId;
        var restored = original.copyWith(
          alarmId: alarmId,
          isEnabled: enabled,
          updatedAt: DateTime.now(),
          clearSnoozeDuration: true,
          clearSnoozeUntil: true,
          clearSnoozeAlarmId: true,
          clearAlarmSyncError: true,
          alarmSyncState:
              enabled ? AlarmSyncState.pending : AlarmSyncState.ready,
          alarmSyncUpdatedAt: DateTime.now(),
        );
        try {
          final written = await _writeSchedule(restored, (resolved) async {
            if (!await _dbHelper.restoreFromTrash(id, resolved)) return false;
            _deletedIds.remove(id);
            _trashedIds.remove(id);
            return true;
          });
          if (written == null) return false;
          restored = written;
          if (enabled) {
            try {
              restored = await _completeOrTrackAlarmSync(
                  restored, await _setAlarm(restored, replaceExisting: false));
            } catch (error) {
              restored = await _markAlarmError(restored, error);
            }
          }
          emit(NoteSaved(restored));
          return true;
        } finally {
          _reservedAlarmIds.remove(alarmId);
        }
      });

  /// Toggle note enabled/disabled
  Future<bool> setDeliveryMode(NoteModel note, NoteDeliveryMode mode,
      [BuildContext? context]) async {
    final current = _findLocalNote(note.id) ?? await _dbHelper.getById(note.id);
    if (current == null) return false;
    return updateNote(current.copyWith(
      isEnabled: true,
      deliveryMode: mode,
      updatedAt: DateTime.now(),
    ));
  }

  Future<void> toggleNoteEnabled(String id, bool isEnabled) =>
      _mutate(id, () => _toggleNoteEnabled(id, isEnabled));

  Future<void> _toggleNoteEnabled(String id, bool isEnabled) async {
    try {
      final index = _notes.indexWhere((n) => n.id == id);
      if (index == -1) return;

      final note = _notes[index];
      final now = DateTime.now();
      final requested = note.copyWith(
        isEnabled: isEnabled,
        updatedAt: now,
        alarmSyncState: AlarmSyncState.pending,
        alarmSyncUpdatedAt: now,
        clearAlarmSyncError: true,
        clearSnoozeUntil: !isEnabled,
        clearSnoozeAlarmId: !isEnabled,
        clearSnoozeDuration: !isEnabled,
      );
      final pendingNote = await _writeSchedule(requested, (resolved) async {
        return await _dbHelper.update(resolved) > 0;
      });
      if (pendingNote == null) return;

      try {
        await _alarmCoordinator.cancelNote(note);
        if (isEnabled) {
          final operation =
              await _setAlarm(pendingNote, replaceExisting: false);
          await _completeOrTrackAlarmSync(pendingNote, operation);
        } else {
          await _markAlarmReady(pendingNote);
        }
      } catch (error, stackTrace) {
        AppLogger.error(
            'Alarm enabled state could not be synchronized', error, stackTrace);
        await _markAlarmError(pendingNote, error);
        emit(NoteError(
          trOrFallback('note.syncSaved',
              'Not kaydedildi ancak hatırlatma kurulamadı. Not listesinden yeniden deneyin.'),
        ));
      }
    } catch (e) {
      emit(NoteError('Not durumu değiştirilemedi: $e'));
    }
  }

  /// Toggle note pinned status
  Future<void> togglePin(String id) => _mutate(id, () => _togglePin(id));

  Future<void> _togglePin(String id) async {
    try {
      final noteIndex = _notes.indexWhere((n) => n.id == id);
      if (noteIndex == -1) return;

      final note = _notes[noteIndex];
      final newNote = note.copyWith(
        isPinned: !note.isPinned,
        updatedAt: DateTime.now(),
      );

      await _dbHelper.update(newNote);
      _publishNote(newNote);
    } catch (e) {
      emit(NoteError('Not sabitlenirken hata oluştu: $e'));
    }
  }

  /// Get note by alarm ID (when alarm triggers)
  Future<NoteModel?> getNoteByAlarmId(int alarmId) async {
    return await _dbHelper.getByAlarmId(alarmId);
  }

  Future<void> retryAlarmSync(String id) =>
      _mutate(id, () => _retryAlarmSync(id));

  Future<void> _retryAlarmSync(String id) async {
    final note = _findLocalNote(id) ?? await _dbHelper.getById(id);
    if (note == null) return;

    if (note.alarmSyncState == AlarmSyncState.pendingDelete) {
      await _deleteNote(note.id, keepInTrash: await _trashPreferences.enabled);
      return;
    }

    final pending = note.copyWith(
      alarmSyncState: AlarmSyncState.pending,
      alarmSyncUpdatedAt: DateTime.now(),
      clearAlarmSyncError: true,
    );
    await _dbHelper.updateAlarmState(pending);
    _publishNote(pending);
    try {
      if (pending.isEnabled) {
        final operation = await _setAlarm(pending);
        if (pending.hasPendingSnooze) {
          await _alarmCoordinator.restoreSnooze(pending);
        }
        await _completeOrTrackAlarmSync(pending, operation);
      } else {
        await _alarmCoordinator.cancelNote(pending);
        await _markAlarmReady(pending);
      }
    } catch (error) {
      await _markAlarmError(pending, error);
      emit(NoteError(trOrFallback(
          'note.syncRetryFailed', 'Hatırlatma yeniden kurulamadı.')));
    }
  }

  Future<AlarmSettings?> snoozeAlarm(
    NoteModel sourceNote,
    AlarmSettings ringingSettings,
    int minutes,
  ) async {
    final note = _findLocalNote(sourceNote.id) ?? sourceNote;
    final snoozeUntil = DateTime.now().add(Duration(minutes: minutes));
    final requested = note.copyWith(
      snoozeAsNotification: false,
      snoozeDuration: minutes,
      snoozeUntil: snoozeUntil,
      snoozeAlarmId: NoteAlarmService.snoozeAlarmId(note, snoozeUntil),
      alarmSyncState: AlarmSyncState.pending,
      alarmSyncUpdatedAt: DateTime.now(),
      clearAlarmSyncError: true,
    );
    final pending = await _writeSchedule(requested, (resolved) async {
      return await _dbHelper.updateAlarmState(resolved) > 0;
    }, snoozeOnly: true);
    if (pending == null) return null;
    try {
      final operation = await _alarmCoordinator.snoozeTracked(
        pending,
        ringingSettings,
        snoozeUntil,
      );
      await _completeOrTrackAlarmSync(pending, operation);
      return operation.value;
    } catch (error, stackTrace) {
      AppLogger.error('Snooze scheduling failed', error, stackTrace);
      await _markAlarmError(pending, error);
      emit(NoteError(trOrFallback(
          'call.snoozeError', 'Erteleme kurulamadı. Tekrar deneyin.')));
      return null;
    }
  }

  Future<void> clearSnoozeForAlarm(String noteId, int alarmId) async {
    final note = _findLocalNote(noteId) ?? await _dbHelper.getById(noteId);
    if (note == null || note.snoozeAlarmId != alarmId) return;
    final cleared = note.copyWith(
      clearSnoozeUntil: true,
      clearSnoozeAlarmId: true,
      clearSnoozeDuration: true,
    );
    await _dbHelper.clearSnoozeState(cleared.id);
    _publishNote(cleared);
  }

  /// Stops audible ringing immediately; recurring reconciliation is tracked in
  /// persisted UI state without extending the call-response critical path.
  Future<void> stopAlarmForUserAction(NoteModel sourceNote, int alarmId) async {
    final note = _findLocalNote(sourceNote.id) ?? sourceNote;
    try {
      final operation =
          await _alarmCoordinator.stopTracked(note, alarmId: alarmId);
      final deferredWork = operation.deferredWork;
      if (deferredWork != null) {
        _queueRuntimeReconciliation(note, deferredWork);
      } else {
        _invalidateListCache();
        emit(NoteLoaded(_notes, listVersion: _listCacheKey));
        unawaited(updateHomeWidget());
      }
    } catch (error, stackTrace) {
      AppLogger.error('Ringing alarm stop failed', error, stackTrace);
      unawaited(_persistRuntimeSyncFailure(note, error));
      rethrow;
    }
  }

  Future<AlarmCommandResult<DateTime>> _setAlarm(
    NoteModel note, {
    bool replaceExisting = true,
  }) async {
    final now = DateTime.now();
    final operation = await PerformanceTrace.measure(
        'alarm_schedule',
        () => _alarmCoordinator.scheduleTrackedNote(
              note,
              now: now,
              replaceExisting: replaceExisting,
            ));
    final scheduledTime = operation.value;
    if (scheduledTime == null) {
      AppLogger.log(
          '⏭️ [NoteCubit] Not scheduling expired alarm ID: ${note.alarmId} (no repeat, past time)');
      return operation;
    }

    AppLogger.log('🔔 Setting alarm:');
    AppLogger.log('   ID: ${note.alarmId}');
    AppLogger.log('   Scheduled: $scheduledTime');
    AppLogger.log('   Now: $now');
    return operation;
  }

  void _publishNote(NoteModel note, {bool notificationFallback = false}) {
    if (_deletedIds.contains(note.id)) return;
    final index = _notes.indexWhere((item) => item.id == note.id);
    if (index == -1) {
      _notes = [..._notes, note];
    } else {
      _notes = [..._notes]..[index] = note;
    }
    _invalidateListCache();
    if (!isClosed) {
      emit(NoteLoaded(_notes,
          listVersion: _listCacheKey,
          notificationFallback: notificationFallback));
    }
    unawaited(updateHomeWidget());
  }

  NoteModel? _findLocalNote(String id) {
    for (final note in _notes) {
      if (note.id == id) {
        return note;
      }
    }
    return null;
  }

  Future<NoteModel> _markAlarmReady(NoteModel note) async {
    final ready = note.copyWith(
      alarmSyncState: AlarmSyncState.ready,
      alarmSyncUpdatedAt: DateTime.now(),
      clearAlarmSyncError: true,
    );
    final updated = await _dbHelper.updateAlarmState(ready);
    if (updated > 0 && ready.isEnabled && ready.nextAlarmTime != null) {
      unawaited(AlarmHealthService().recordSuccess().catchError((Object _) {}));
    }
    _publishNote(ready);
    return ready;
  }

  Future<NoteModel> _markAlarmError(
    NoteModel note,
    Object error, {
    AlarmSyncState state = AlarmSyncState.error,
  }) async {
    final failed = note.copyWith(
      alarmSyncState: state,
      alarmSyncUpdatedAt: DateTime.now(),
      alarmSyncError: error.toString(),
    );
    await _dbHelper.updateAlarmState(failed);
    _publishNote(failed);
    return failed;
  }

  Future<NoteModel> _completeOrTrackAlarmSync(
    NoteModel pending,
    AlarmCommandResult<dynamic> operation,
  ) async {
    final deferredWork = operation.deferredWork;
    if (deferredWork == null) {
      return _markAlarmReady(pending);
    }
    _trackDeferredAlarmSync(pending, deferredWork);
    return pending;
  }

  void _trackDeferredAlarmSync(
    NoteModel pending,
    Future<void> Function() deferredWork,
  ) {
    unawaited(() async {
      Object? failure;
      try {
        await PerformanceTrace.measure('alarm_deferred_coverage', deferredWork);
      } catch (error, stackTrace) {
        failure = error;
        AppLogger.error(
            'Deferred alarm reconciliation failed', error, stackTrace);
      }

      try {
        await _mutate(pending.id, () async {
          final current = await _currentPendingSync(pending);
          if (current == null) return;
          final error = failure;
          if (error == null) {
            await _markAlarmReady(current);
          } else {
            await _markAlarmError(current, error);
            if (!isClosed) {
              emit(NoteError(
                trOrFallback('note.syncCoverageFailed',
                    'Tekrarlanan hatırlatmaların tümü kurulamadı. Not listesinden yeniden deneyin.'),
              ));
            }
          }
        });
      } catch (error, stackTrace) {
        AppLogger.error(
            'Alarm sync state could not be persisted', error, stackTrace);
      }
    }());
  }

  void _queueRuntimeReconciliation(
    NoteModel sourceNote,
    Future<void> Function() deferredWork,
  ) {
    unawaited(() async {
      final current = _findLocalNote(sourceNote.id) ??
          await _dbHelper.getById(sourceNote.id);
      if (current == null || !_sameAlarmDefinition(current, sourceNote)) {
        return;
      }

      final pending = current.copyWith(
        alarmSyncState: AlarmSyncState.pending,
        alarmSyncUpdatedAt: DateTime.now(),
        clearAlarmSyncError: true,
      );
      await _dbHelper.updateAlarmState(pending);
      _publishNote(pending);
      try {
        await PerformanceTrace.measure('alarm_deferred_coverage', deferredWork);
        if (await _isCurrentPendingSync(pending)) {
          await _markAlarmReady(pending);
        }
      } catch (error, stackTrace) {
        AppLogger.error(
          'Deferred alarm reconciliation failed for note=${pending.id}',
          error,
          stackTrace,
        );
        if (await _isCurrentPendingSync(pending)) {
          await _markAlarmError(pending, error);
          if (!isClosed) {
            emit(NoteError(
              trOrFallback('note.syncCoverageFailed',
                  'Tekrarlanan hatırlatmaların tümü kurulamadı. Not listesinden yeniden deneyin.'),
            ));
          }
        }
      }
    }());
  }

  Future<void> _persistRuntimeSyncFailure(NoteModel note, Object error) async {
    final current = _findLocalNote(note.id) ?? await _dbHelper.getById(note.id);
    if (current == null || !_sameAlarmDefinition(current, note)) {
      return;
    }
    await _markAlarmError(current, error);
  }

  Future<bool> _isCurrentPendingSync(NoteModel pending) async =>
      await _currentPendingSync(pending) != null;

  Future<NoteModel?> _currentPendingSync(NoteModel pending) async {
    final current =
        _findLocalNote(pending.id) ?? await _dbHelper.getById(pending.id);
    if (current?.alarmSyncState == AlarmSyncState.pending &&
        current?.alarmSyncUpdatedAt == pending.alarmSyncUpdatedAt) {
      return current;
    }
    return null;
  }

  bool _sameAlarmDefinition(NoteModel left, NoteModel right) {
    return left.alarmId == right.alarmId &&
        left.isEnabled == right.isEnabled &&
        left.deliveryMode == right.deliveryMode &&
        left.monthlyDay == right.monthlyDay &&
        left.alarmTime == right.alarmTime &&
        jsonEncode(left.repeatDays) == jsonEncode(right.repeatDays);
  }

  TemplateContact getDefaultContact() {
    return TemplateContacts.defaultContact;
  }

  List<TemplateContact> getTemplateContacts() {
    return TemplateContacts.all;
  }

  /// Coalesces widget writes so rapid CRUD actions never block visible UI and
  /// only the latest note snapshot reaches the Android RemoteViews widget.
  Future<void> updateHomeWidget([BuildContext? context, bool force = false]) {
    if (!_alarmIdsHydrated && _notes.isEmpty) {
      return _hydrateAndUpdateHomeWidget(force);
    }
    if (isClosed) return Future.value();
    final safeContext = context != null && context.mounted ? context : null;
    return _widgetSyncHelper.scheduleUpdate(() => _notes, safeContext, force);
  }

  Future<void> _hydrateAndUpdateHomeWidget(bool force) async {
    try {
      final read = _readNotes();
      final readRevision = _notesReadRevision;
      final loaded = await read;
      if (isClosed) return;
      if (!_alarmIdsHydrated && _notes.isEmpty) {
        _applyReadSnapshot(loaded, readRevision);
        _alarmIdsHydrated = true;
        _hasLoadedNotes = true;
        _invalidateListCache();
        emit(NoteLoaded(_notes, listVersion: _listCacheKey));
      }
    } catch (e) {
      AppLogger.log('Widget hydration before sync failed: $e');
      return;
    }
    if (isClosed) return;
    return _widgetSyncHelper.scheduleUpdate(() => _notes, null, force);
  }

  Future<void> _hydrateSchedules() async {
    final read = _readNotes();
    final revision = _notesReadRevision;
    final loaded = await read;
    if (_alarmIdsHydrated) return;
    _applyReadSnapshot(loaded, revision);
    _alarmIdsHydrated = true;
    _invalidateListCache();
  }

  Future<int> _generateAlarmId() async {
    if (!_alarmIdsHydrated) await _hydrateSchedules();
    final existingIds = <int>{
      for (final note in _notes) note.alarmId,
      ..._reservedAlarmIds,
    };

    var candidate = DateTime.now().microsecondsSinceEpoch % 0x7fffffff;
    if (candidate <= 0) candidate = 1;

    while (existingIds.contains(candidate)) {
      candidate++;
      if (candidate > 0x7fffffff) {
        candidate = 1;
      }
    }

    _reservedAlarmIds.add(candidate);
    return candidate;
  }
}
