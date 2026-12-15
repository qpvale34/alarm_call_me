import 'dart:async';
import 'dart:io';

import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/trashed_note.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';

/// Database helper for notes
class NoteDbHelper {
  static const schemaVersion = 17;
  static final NoteDbHelper _instance = NoteDbHelper._internal();
  factory NoteDbHelper() => _instance;
  NoteDbHelper._internal();
  NoteDbHelper.forTesting();

  Database? _db;
  Completer<Database>? _initCompleter;

  static String? _cachedPassword;
  final _secureStorage = const FlutterSecureStorage();
  bool _isRecovering = false;
  bool _didQuarantineCorruptDb = false;

  /// Returns true once if a corrupt/unreadable database file had to be
  /// quarantined during initialization.
  bool consumeQuarantinedDbNotice() {
    final value = _didQuarantineCorruptDb;
    _didQuarantineCorruptDb = false;
    return value;
  }

  /// Determines whether an `openDatabase` failure represents an unreadable or
  /// corrupt SQLCipher/SQLite header before schema migration started.
  ///
  /// Migration failures (`migrationStarted == true`) or transient filesystem
  /// errors must NEVER rename/quarantine `notes.db`.
  static bool shouldQuarantineCorruptDb(
    Object error, {
    required bool migrationStarted,
  }) {
    if (migrationStarted) {
      return false;
    }
    final text = error.toString().toLowerCase();
    return text.contains('file is not a database') ||
        text.contains('file is encrypted or is not a database') ||
        text.contains('sqlite_notadb') ||
        text.contains('hmac check failed') ||
        text.contains('database disk image is malformed') ||
        text.contains('sqlite_corrupt') ||
        text.contains('code 26') ||
        text.contains('code 11');
  }

  Future<String> _getDbPassword() async {
    if (_cachedPassword != null) {
      return _cachedPassword!;
    }

    try {
      String? password = await _secureStorage.read(key: 'db_password');

      if (password == null) {
        final prefs = await SharedPreferences.getInstance();
        final oldPassword = prefs.getString('db_password');

        if (oldPassword != null) {
          AppLogger.log(
            '🔐 [NoteDbHelper] Migrating password from SharedPreferences to SecureStorage.',
          );
          password = oldPassword;
          await _secureStorage.write(key: 'db_password', value: password);
          await prefs.remove('db_password');
        } else {
          AppLogger.log(
            '🔐 [NoteDbHelper] No password found, generating new one...',
          );
          password = const Uuid().v4();
          await _secureStorage.write(key: 'db_password', value: password);
        }
      } else {
        AppLogger.log(
          '🔐 [NoteDbHelper] DB password retrieved from SecureStorage.',
        );
      }
      _cachedPassword = password;
      return password;
    } catch (e) {
      AppLogger.log(
        '❌ [NoteDbHelper] Error accessing SecureStorage for password: $e',
      );
      rethrow;
    }
  }

  Future<Database> get db async {
    if (_db != null) return _db!;

    if (_initCompleter != null) {
      AppLogger.log('⏳ [NoteDbHelper] Waiting for existing initialization...');
      return _initCompleter!.future;
    }

    _initCompleter = Completer<Database>();
    try {
      _db = await _initDb();
      _initCompleter!.complete(_db);
      return _db!;
    } catch (e, stack) {
      _initCompleter!.completeError(e, stack);
      _initCompleter = null;
      rethrow;
    }
  }

  Future<Database> _initDb() async {
    try {
      AppLogger.log('📁 [NoteDbHelper] Initializing database...');
      final directory = await getApplicationDocumentsDirectory();
      final path = p.join(directory.path, 'notes.db');
      final password = await _getDbPassword();

      final dbFile = File(path);
      if (dbFile.existsSync()) {
        AppLogger.log('📁 [NoteDbHelper] Existing database file found.');
      }

      AppLogger.log('🚀 [NoteDbHelper] Opening database with password...');
      var migrationStarted = false;
      try {
        final database = await openDatabase(
          path,
          password: password,
          version: schemaVersion,
          onCreate: (db, version) async {
            migrationStarted = true;
            AppLogger.log('🏗️ [NoteDbHelper] Creating tables...');
            await db.execute('''
              CREATE TABLE notes (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                textContent TEXT,
                voiceNotePath TEXT,
                audioFilePath TEXT,
                imagePaths TEXT,
                videoPaths TEXT,
                links TEXT,
                contactId TEXT NOT NULL,
                contactName TEXT NOT NULL,
                contactImagePath TEXT,
                notificationAvatarPath TEXT,
                alarmTime TEXT NOT NULL,
                isEnabled INTEGER NOT NULL DEFAULT 1,
                alarmId INTEGER NOT NULL,
                ringtonePath TEXT,
                snoozeDuration INTEGER,
                repeatDays TEXT,
                createdAt TEXT NOT NULL,
                updatedAt TEXT NOT NULL,
                isPinned INTEGER NOT NULL DEFAULT 0,
                alarmSyncState TEXT NOT NULL DEFAULT 'ready',
                alarmSyncUpdatedAt TEXT,
                alarmSyncError TEXT,
                snoozeUntil TEXT,
                snoozeAlarmId INTEGER,
            snoozeAsNotification INTEGER NOT NULL DEFAULT 0,
                colorPalette TEXT,
                titleColorPalette TEXT,
                readerVoiceName TEXT,
                readerVoiceLocale TEXT,
                deliveryMode TEXT NOT NULL DEFAULT 'call',
                monthlyDay INTEGER
              )
            ''');
            await _createNoteIndexes(db);
            await _createIntegrationTables(db);
            await createTrashTable(db);
            AppLogger.log('✅ [NoteDbHelper] Tables created.');
          },
          onUpgrade: (db, oldVersion, newVersion) async {
            migrationStarted = true;
            if (oldVersion < 17) {
              await _addColumnIfMissing(db, 'notes', 'snoozeAsNotification',
                  'INTEGER NOT NULL DEFAULT 0');
            }
            if (oldVersion < 15) await createTrashTable(db);
            if (oldVersion < 16) {
              await _addColumnIfMissing(db, 'notes', 'readerVoiceName', 'TEXT');
              await _addColumnIfMissing(
                  db, 'notes', 'readerVoiceLocale', 'TEXT');
            }
            if (oldVersion < 13) {
              await _addColumnIfMissing(
                  db, 'notes', 'deliveryMode', "TEXT NOT NULL DEFAULT 'call'");
              await _addColumnIfMissing(db, 'notes', 'monthlyDay', 'INTEGER');
            }
            if (oldVersion < 14) {
              await _addColumnIfMissing(
                  db, 'notes', 'titleColorPalette', 'TEXT');
              AppLogger.log('✅ [NoteDbHelper] Migration to v14 successful.');
            }
            AppLogger.log(
              '🆙 [NoteDbHelper] Upgrading from $oldVersion to $newVersion...',
            );
            if (oldVersion < 2) {
              await _addColumnIfMissing(db, 'notes', 'ringtonePath', 'TEXT');
              await _addColumnIfMissing(
                db,
                'notes',
                'snoozeDuration',
                'INTEGER',
              );
              await _addColumnIfMissing(db, 'notes', 'repeatDays', 'TEXT');
              AppLogger.log('✅ [NoteDbHelper] Migration to v2 successful.');
            }
            if (oldVersion < 3) {
              await _addColumnIfMissing(db, 'notes', 'audioFilePath', 'TEXT');
              AppLogger.log('✅ [NoteDbHelper] Migration to v3 successful.');
            }
            if (oldVersion < 4) {
              await _addColumnIfMissing(
                db,
                'notes',
                'isPinned',
                'INTEGER NOT NULL DEFAULT 0',
              );
              AppLogger.log('✅ [NoteDbHelper] Migration to v4 successful.');
            }
            if (oldVersion < 5) {
              await _createNoteIndexes(db);
              AppLogger.log('✅ [NoteDbHelper] Migration to v5 successful.');
            }
            if (oldVersion < 6) {
              await _addColumnIfMissing(
                db,
                'notes',
                'alarmSyncState',
                "TEXT NOT NULL DEFAULT 'ready'",
              );
              await _addColumnIfMissing(
                db,
                'notes',
                'alarmSyncUpdatedAt',
                'TEXT',
              );
              await _addColumnIfMissing(db, 'notes', 'alarmSyncError', 'TEXT');
              await _addColumnIfMissing(db, 'notes', 'snoozeUntil', 'TEXT');
              await _addColumnIfMissing(
                db,
                'notes',
                'snoozeAlarmId',
                'INTEGER',
              );
              await _createNoteIndexes(db);
              AppLogger.log('✅ [NoteDbHelper] Migration to v6 successful.');
            }
            if (oldVersion < 7) {
              await _addColumnIfMissing(
                db,
                'notes',
                'notificationAvatarPath',
                'TEXT',
              );
              AppLogger.log('✅ [NoteDbHelper] Migration to v7 successful.');
            }
            if (oldVersion < 8) {
              await _createIntegrationTables(db);
              AppLogger.log('✅ [NoteDbHelper] Migration to v8 successful.');
            }
            if (oldVersion < 9) {
              await _createIntegrationTables(db);
              AppLogger.log('✅ [NoteDbHelper] Migration to v9 successful.');
            }
            if (oldVersion < 10) {
              AppLogger.log('✅ [NoteDbHelper] Migration to v10 skipped.');
            }
            if (oldVersion < 11) {
              await _cleanupCalendarIntegration(db);
              AppLogger.log('✅ [NoteDbHelper] Migration to v11 successful.');
            }
            if (oldVersion < 12) {
              await _addColumnIfMissing(db, 'notes', 'colorPalette', 'TEXT');
              AppLogger.log('✅ [NoteDbHelper] Migration to v12 successful.');
            }
          },
        );
        _isRecovering = false;
        AppLogger.log('🏁 [NoteDbHelper] Database initialization complete.');
        return database;
      } catch (e) {
        if (_isRecovering ||
            !shouldQuarantineCorruptDb(e, migrationStarted: migrationStarted)) {
          AppLogger.log(
            '❌ [NoteDbHelper] Database open/migration failed (quarantine skipped to protect user data): $e',
          );
          _isRecovering = false;
          rethrow;
        }

        _isRecovering = true;
        AppLogger.log(
          '❌ [NoteDbHelper] Unreadable/corrupt DB header detected. Quarantining file and retrying once...',
        );
        try {
          if (await dbFile.exists()) {
            final backupName =
                'notes_corrupt_${DateTime.now().millisecondsSinceEpoch}.db';
            final backupPath = p.join(directory.path, backupName);
            await dbFile.rename(backupPath);
            _didQuarantineCorruptDb = true;
            AppLogger.log(
              '🛟 [NoteDbHelper] Corrupted DB quarantined as $backupName',
            );
          }
        } catch (delError) {
          AppLogger.log(
            '⚠️ [NoteDbHelper] Failed to quarantine corrupted DB: $delError',
          );
          _isRecovering = false;
          rethrow;
        }
        return await _initDb();
      }
    } catch (e, stack) {
      AppLogger.log('🛑 [NoteDbHelper] FATAL ERROR during initialization: $e');
      AppLogger.log(stack.toString());
      rethrow;
    }
  }

  static Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String definition,
  ) async {
    final rows = await db.rawQuery('PRAGMA table_info($table)');
    final exists = rows.any((row) => row['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  static Future<void> _createNoteIndexes(Database db) async {
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_notes_alarmId ON notes(alarmId)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_notes_isEnabled ON notes(isEnabled)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_notes_alarmSyncState ON notes(alarmSyncState)',
    );
  }

  static Future<void> _createIntegrationTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS integration_state (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updatedAt TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _cleanupCalendarIntegration(Database db) async {
    await db.execute('DROP TABLE IF EXISTS calendar_links');
    await db.delete(
      'integration_state',
      where: 'key LIKE ? OR key IN (?, ?, ?, ?)',
      whereArgs: [
        'device_calendar_%',
        'calendar_show_note_title',
        'calendar_enabled',
        'calendar_id',
        'calendar_links',
      ],
    );
  }

  /// Insert a new note
  Future<NoteModel> insert(NoteModel note) async {
    final dbClient = await db;
    await dbClient.insert('notes', note.toMap());
    return note;
  }

  /// Update an existing note
  Future<int> update(NoteModel note) async {
    final dbClient = await db;
    return await dbClient.update(
      'notes',
      note.copyWith(updatedAt: DateTime.now()).toMap(),
      where: 'id = ?',
      whereArgs: [note.id],
    );
  }

  /// Repairs derived avatar paths without making the note look user-edited.
  Future<int> updateCallerAvatarPaths({
    required String noteId,
    required String? contactImagePath,
    required String? notificationAvatarPath,
  }) async {
    final dbClient = await db;
    return dbClient.update(
      'notes',
      {
        'contactImagePath': contactImagePath,
        'notificationAvatarPath': notificationAvatarPath,
      },
      where: 'id = ?',
      whereArgs: [noteId],
    );
  }

  /// The table is in the same SQLCipher database as live notes.
  static Future<void> createTrashTable(DatabaseExecutor executor) async {
    await executor.execute('''CREATE TABLE IF NOT EXISTS note_trash (
      id TEXT PRIMARY KEY, payload TEXT NOT NULL, deletedAt TEXT NOT NULL
    )''');
    await executor.execute(
        'CREATE INDEX IF NOT EXISTS idx_note_trash_deletedAt ON note_trash(deletedAt)');
  }

  Future<bool> moveToTrash(NoteModel note, {DateTime? deletedAt}) async {
    final client = await db;
    return client.transaction((txn) async {
      final deleted =
          await txn.delete('notes', where: 'id = ?', whereArgs: [note.id]);
      if (deleted == 0) return false;
      await txn.insert(
          'note_trash',
          TrashedNote(note: note, deletedAt: deletedAt ?? DateTime.now())
              .toMap());
      return true;
    });
  }

  Future<List<TrashedNote>> getTrash() async {
    final rows =
        await (await db).query('note_trash', orderBy: 'deletedAt DESC');
    return rows.map(TrashedNote.fromMap).toList();
  }

  Future<TrashedNote?> getTrashEntry(String id) async {
    final rows = await (await db)
        .query('note_trash', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : TrashedNote.fromMap(rows.first);
  }

  Future<bool> restoreFromTrash(String id, NoteModel restored) async {
    if (id != restored.id) throw ArgumentError('Mismatched restored note');
    return (await db).transaction((txn) async {
      final trash = await txn.query('note_trash',
          columns: ['id'], where: 'id = ?', whereArgs: [id]);
      if (trash.isEmpty) return false;
      final existing = await txn.query('notes',
          columns: ['id'], where: 'id = ?', whereArgs: [id]);
      if (existing.isNotEmpty) return false;
      await txn.insert('notes', restored.toMap());
      await txn.delete('note_trash', where: 'id = ?', whereArgs: [id]);
      return true;
    });
  }

  Future<int> deleteTrashEntry(String id) async =>
      (await db).delete('note_trash', where: 'id = ?', whereArgs: [id]);

  Future<int> emptyTrash() async => (await db).delete('note_trash');

  Future<int> pruneExpiredTrash({DateTime? now}) async => (await db).delete(
        'note_trash',
        where: 'deletedAt <= ?',
        whereArgs: [
          (now ?? DateTime.now())
              .toUtc()
              .subtract(TrashedNote.retention)
              .toIso8601String()
        ],
      );

  /// Delete a note by ID
  Future<int> delete(String id) async {
    final dbClient = await db;
    return await dbClient.delete(
      'notes',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Get all notes
  Future<List<NoteModel>> getAll() async {
    final dbClient = await db;
    final result = await dbClient.query(
      'notes',
      orderBy: 'isPinned DESC, alarmTime ASC',
    );
    return result.map((e) => NoteModel.fromMap(e)).toList();
  }

  /// Get a note by ID
  Future<NoteModel?> getById(String id) async {
    final dbClient = await db;
    final result = await dbClient.query(
      'notes',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (result.isNotEmpty) {
      return NoteModel.fromMap(result.first);
    }
    return null;
  }

  /// Get a note by alarm ID
  Future<NoteModel?> getByAlarmId(int alarmId) async {
    final dbClient = await db;
    final result = await dbClient.query(
      'notes',
      where: 'alarmId = ?',
      whereArgs: [alarmId],
    );
    if (result.isNotEmpty) {
      return NoteModel.fromMap(result.first);
    }
    return null;
  }

  /// Get enabled notes only
  Future<List<NoteModel>> getEnabled() async {
    final dbClient = await db;
    final result = await dbClient.query(
      'notes',
      where: 'isEnabled = ?',
      whereArgs: [1],
      orderBy: 'alarmTime ASC',
    );
    return result.map((e) => NoteModel.fromMap(e)).toList();
  }

  /// Toggle note enabled status
  Future<int> toggleEnabled(String id, bool isEnabled) async {
    final dbClient = await db;
    return await dbClient.update(
      'notes',
      {
        'isEnabled': isEnabled ? 1 : 0,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> updateAlarmState(NoteModel note) =>
      _writeAlarmState(note, checkRevision: false);

  /// Startup and the background worker must not overwrite a more recent edit.
  Future<int> updateAlarmStateIfCurrent(NoteModel note) =>
      _writeAlarmState(note, checkRevision: true);

  Future<int> _writeAlarmState(NoteModel note,
      {required bool checkRevision}) async {
    final dbClient = await db;
    return dbClient.update(
      'notes',
      {
        if (checkRevision) 'deliveryMode': note.deliveryMode.name,
        'alarmSyncState': note.alarmSyncState.storageValue,
        'alarmSyncUpdatedAt': note.alarmSyncUpdatedAt?.toIso8601String(),
        'alarmSyncError': note.alarmSyncError,
        'snoozeDuration': note.snoozeDuration,
        'snoozeUntil': note.snoozeUntil?.toIso8601String(),
        'snoozeAlarmId': note.snoozeAlarmId,
        'snoozeAsNotification': note.snoozeAsNotification ? 1 : 0,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: checkRevision ? 'id = ? AND updatedAt = ?' : 'id = ?',
      whereArgs: [note.id, if (checkRevision) note.updatedAt.toIso8601String()],
    );
  }

  Future<int> clearSnoozeState(String noteId) async {
    final dbClient = await db;
    return dbClient.update(
      'notes',
      {
        'snoozeDuration': null,
        'snoozeUntil': null,
        'snoozeAlarmId': null,
        'snoozeAsNotification': 0,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [noteId],
    );
  }

  Future<List<NoteModel>> getAwaitingAlarmSync() async {
    final dbClient = await db;
    final result = await dbClient.query(
      'notes',
      where: 'alarmSyncState != ?',
      whereArgs: [AlarmSyncState.ready.storageValue],
      orderBy: 'alarmSyncUpdatedAt ASC',
    );
    return result.map((row) => NoteModel.fromMap(row)).toList();
  }

  Future<List<NoteModel>> getNotesWithSnooze() async {
    final dbClient = await db;
    final result = await dbClient.query(
      'notes',
      where: 'snoozeUntil IS NOT NULL AND snoozeAlarmId IS NOT NULL',
    );
    return result.map((row) => NoteModel.fromMap(row)).toList();
  }

  /// Get upcoming notes (alarm time in future)
  Future<List<NoteModel>> getUpcoming() async {
    final dbClient = await db;
    final now = DateTime.now().toIso8601String();
    final result = await dbClient.query(
      'notes',
      where: 'alarmTime > ? AND isEnabled = 1',
      whereArgs: [now],
      orderBy: 'alarmTime ASC',
    );
    return result.map((e) => NoteModel.fromMap(e)).toList();
  }

  Future<void> putIntegrationValue(String key, String value) async {
    final dbClient = await db;
    await dbClient.insert(
      'integration_state',
      {
        'key': key,
        'value': value,
        'updatedAt': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<String?> getIntegrationValue(String key) async {
    final dbClient = await db;
    final rows = await dbClient.query(
      'integration_state',
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> deleteIntegrationValue(String key) async {
    final dbClient = await db;
    await dbClient.delete(
      'integration_state',
      where: 'key = ?',
      whereArgs: [key],
    );
  }

  Future<void> deleteIntegrationValuesBefore({
    required String prefix,
    required DateTime cutoff,
  }) async {
    final dbClient = await db;
    await dbClient.delete(
      'integration_state',
      where: 'key LIKE ? AND updatedAt < ?',
      whereArgs: ['$prefix%', cutoff.toIso8601String()],
    );
  }
}
