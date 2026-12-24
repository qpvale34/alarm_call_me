import 'dart:convert';

import 'package:clock_analog/model/template_contact.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:flutter/foundation.dart';

enum AlarmSyncState {
  ready('ready'),
  pending('pending'),
  error('error'),
  pendingDelete('pending_delete');

  const AlarmSyncState(this.storageValue);

  final String storageValue;

  static AlarmSyncState fromStorage(String? value) {
    for (final state in AlarmSyncState.values) {
      if (state.storageValue == value || state.name == value) {
        return state;
      }
    }
    return AlarmSyncState.ready;
  }
}

enum NoteDeliveryMode { call, notification }

/// Note Model for NoteCaller App
/// Represents a scheduled note that triggers as a phone call
@immutable
class NoteModel {
  final String id;
  final String title;
  final String? textContent;
  final String? voiceNotePath;
  final List<String> voiceNotePaths;
  List<String> get allVoiceNotePaths => List.unmodifiable(<String>{
        if (voiceNotePath != null && voiceNotePath!.isNotEmpty) voiceNotePath!,
        ...voiceNotePaths
      }.toList());
  final String? audioFilePath;
  final List<String>? imagePaths;
  final List<String>? videoPaths;
  final List<String>? links;
  final String contactId;
  final String contactName;
  final String? contactImagePath;
  final String? notificationAvatarPath;
  final DateTime alarmTime;
  final bool isEnabled;
  final NoteDeliveryMode deliveryMode;
  final int? monthlyDay;
  final int alarmId;
  final String? ringtonePath;
  final int? snoozeDuration; // in minutes: 5, 10, 15, 30
  final List<int>? repeatDays; // 0=Mon..6=Sun, or [-1] for daily
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool isPinned;
  final AlarmSyncState alarmSyncState;
  final DateTime? alarmSyncUpdatedAt;
  final String? alarmSyncError;
  final DateTime? snoozeUntil;
  final int? snoozeAlarmId;
  final bool snoozeAsNotification;
  final String? colorPalette;
  final String? titleColorPalette;
  final String? readerVoiceName;
  final String? readerVoiceLocale;
  (String, String)? get readerVoice =>
      switch ((readerVoiceName, readerVoiceLocale)) {
        (final String name, final String locale)
            when name.isNotEmpty && locale.isNotEmpty =>
          (name, locale),
        _ => null,
      };

  NoteModel({
    required this.id,
    required this.title,
    this.textContent,
    this.voiceNotePath,
    List<String> voiceNotePaths = const [],
    this.audioFilePath,
    List<String>? imagePaths,
    List<String>? videoPaths,
    List<String>? links,
    required this.contactId,
    required this.contactName,
    this.contactImagePath,
    this.notificationAvatarPath,
    required this.alarmTime,
    this.isEnabled = true,
    this.deliveryMode = NoteDeliveryMode.call,
    this.monthlyDay,
    required this.alarmId,
    this.ringtonePath,
    this.snoozeDuration,
    List<int>? repeatDays,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.isPinned = false,
    this.alarmSyncState = AlarmSyncState.ready,
    this.alarmSyncUpdatedAt,
    this.alarmSyncError,
    this.snoozeUntil,
    this.snoozeAlarmId,
    this.snoozeAsNotification = false,
    this.colorPalette,
    this.titleColorPalette,
    this.readerVoiceName,
    this.readerVoiceLocale,
  })  : voiceNotePaths = List.unmodifiable(voiceNotePaths
            .where((e) => e.isNotEmpty && e != voiceNotePath)
            .toSet()),
        imagePaths =
            imagePaths == null ? null : List<String>.unmodifiable(imagePaths),
        videoPaths =
            videoPaths == null ? null : List<String>.unmodifiable(videoPaths),
        links = links == null ? null : List<String>.unmodifiable(links),
        repeatDays =
            repeatDays == null ? null : List<int>.unmodifiable(repeatDays),
        createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// Check if note has any content
  bool get hasContent =>
      (textContent != null && textContent!.isNotEmpty) ||
      hasVoice ||
      audioFilePath != null ||
      (imagePaths != null && imagePaths!.isNotEmpty) ||
      (videoPaths != null && videoPaths!.isNotEmpty) ||
      (links != null && links!.isNotEmpty);

  /// Check if note has voice recording
  bool get hasVoice => allVoiceNotePaths.isNotEmpty;

  /// Check if note has audio file (MP3, etc.)
  bool get hasAudioFile => audioFilePath != null && audioFilePath!.isNotEmpty;

  /// Check if note has text
  bool get hasText => textContent != null && textContent!.isNotEmpty;

  /// Check if note has images
  bool get hasImages => imagePaths != null && imagePaths!.isNotEmpty;

  /// Check if note has videos
  bool get hasVideos => videoPaths != null && videoPaths!.isNotEmpty;

  /// Check if note has links
  bool get hasLinks => links != null && links!.isNotEmpty;

  /// Check if note has multimedia attachments (images, videos, links, or audio file)
  bool get hasMultimedia => hasImages || hasVideos || hasLinks || hasAudioFile;

  /// Check if note has non-blank text to read via TTS
  bool get hasTextToRead =>
      textContent != null && textContent!.trim().isNotEmpty;

  /// Check if note repeats
  bool get isRepeating => RepeatUtils.isRepeating(repeatDays);

  /// Check if note repeats daily (sentinel value -1)
  bool get isDaily => RepeatUtils.isDaily(repeatDays);

  bool get isMonthly => RepeatUtils.isMonthly(repeatDays);

  bool get hasPendingSnooze =>
      isEnabled &&
      snoozeUntil != null &&
      snoozeUntil!.isAfter(DateTime.now()) &&
      snoozeAlarmId != null;

  bool get hasAlarmSyncProblem =>
      alarmSyncState == AlarmSyncState.error ||
      alarmSyncState == AlarmSyncState.pendingDelete;

  bool get isMarkedForDelete => alarmSyncState == AlarmSyncState.pendingDelete;

  String? get callerDisplayImagePath =>
      contactImagePath ?? notificationAvatarPath;

  String? localizedTemplateAvatar(String languageCode) {
    final template = TemplateContacts.getById(contactId);
    if (template == null || template.englishImagePath == null) return null;
    final path = TemplateContacts.resolveImagePath(callerDisplayImagePath);
    if (path != null &&
        path != template.imagePath &&
        path != template.englishImagePath) {
      return null;
    }
    return template.imagePathForLanguage(languageCode);
  }

  String? callerDisplayImagePathForLanguage(String languageCode) =>
      localizedTemplateAvatar(languageCode) ?? callerDisplayImagePath;

  String? get callerNotificationImagePath =>
      localizedTemplateAvatar('tr') ??
      notificationAvatarPath ??
      contactImagePath;

  /// Calculate the next alarm occurrence for repeating or snoozed notes.
  /// Returns null if the note has no future occurrence.
  DateTime? get nextAlarmTime {
    final scheduledNext = RepeatUtils.nextOccurrence(alarmTime, repeatDays,
        monthlyDay: monthlyDay);
    if (!hasPendingSnooze) {
      return scheduledNext;
    }
    if (scheduledNext == null) {
      return snoozeUntil;
    }
    return snoozeUntil!.isBefore(scheduledNext) ? snoozeUntil : scheduledNext;
  }

  /// Check if alarm is in the past
  /// Repeating notes that are enabled are NEVER considered expired!
  bool get isExpired {
    if (hasPendingSnooze) return false;
    if (isRepeating && isEnabled) return false;
    return alarmTime.isBefore(DateTime.now());
  }

  static String? _legacyVoicePath(String? raw) {
    if (raw == null || !raw.startsWith('notecaller:voices:')) return raw;
    final paths = _decodeVoicePaths(raw);
    return paths.isEmpty ? null : paths.first;
  }

  static List<String> _decodeVoicePaths(String? raw) {
    if (raw == null) return const [];
    if (!raw.startsWith('notecaller:voices:')) {
      return raw.isEmpty ? const [] : [raw];
    }
    try {
      final value = jsonDecode(raw.substring('notecaller:voices:'.length));
      return value is List
          ? value.whereType<String>().where((path) => path.isNotEmpty).toList()
          : const [];
    } on FormatException {
      return const [];
    }
  }

  /// Convert to Map for SQLite storage
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'title': title,
      'textContent': textContent,
      'voiceNotePath': allVoiceNotePaths.length > 1
          ? 'notecaller:voices:${jsonEncode(allVoiceNotePaths)}'
          : (allVoiceNotePaths.isEmpty ? null : allVoiceNotePaths.first),
      'audioFilePath': audioFilePath,
      'imagePaths': imagePaths != null ? jsonEncode(imagePaths) : null,
      'videoPaths': videoPaths != null ? jsonEncode(videoPaths) : null,
      'links': links != null ? jsonEncode(links) : null,
      'contactId': contactId,
      'contactName': contactName,
      'contactImagePath': contactImagePath,
      'notificationAvatarPath': notificationAvatarPath,
      'alarmTime': alarmTime.toIso8601String(),
      'isEnabled': isEnabled ? 1 : 0,
      'deliveryMode': deliveryMode.name,
      'monthlyDay': monthlyDay,
      'alarmId': alarmId,
      'ringtonePath': ringtonePath,
      'snoozeDuration': snoozeDuration,
      'repeatDays': repeatDays != null ? jsonEncode(repeatDays) : null,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'isPinned': isPinned ? 1 : 0,
      'alarmSyncState': alarmSyncState.storageValue,
      'alarmSyncUpdatedAt': alarmSyncUpdatedAt?.toIso8601String(),
      'alarmSyncError': alarmSyncError,
      'snoozeUntil': snoozeUntil?.toIso8601String(),
      'snoozeAlarmId': snoozeAlarmId,
      'snoozeAsNotification': snoozeAsNotification ? 1 : 0,
      'colorPalette': colorPalette,
      'titleColorPalette': titleColorPalette,
      'readerVoiceName': readerVoiceName,
      'readerVoiceLocale': readerVoiceLocale,
    };
  }

  /// Create from SQLite Map
  factory NoteModel.fromMap(Map<String, dynamic> map) {
    return NoteModel(
      id: map['id'] as String,
      title: map['title'] as String,
      textContent: map['textContent'] as String?,
      voiceNotePath: _legacyVoicePath(map['voiceNotePath'] as String?),
      voiceNotePaths: _decodeVoicePaths(map['voiceNotePath'] as String?),
      audioFilePath: map['audioFilePath'] as String?,
      imagePaths: map['imagePaths'] != null
          ? List<String>.from(jsonDecode(map['imagePaths'] as String))
          : null,
      videoPaths: map['videoPaths'] != null
          ? List<String>.from(jsonDecode(map['videoPaths'] as String))
          : null,
      links: map['links'] != null
          ? List<String>.from(jsonDecode(map['links'] as String))
          : null,
      contactId: map['contactId'] as String,
      contactName: map['contactName'] as String,
      contactImagePath:
          TemplateContacts.resolveImagePath(map['contactImagePath'] as String?),
      notificationAvatarPath: TemplateContacts.resolveImagePath(
          map['notificationAvatarPath'] as String?),
      alarmTime: DateTime.parse(map['alarmTime'] as String),
      isEnabled: (map['isEnabled'] as int) == 1,
      deliveryMode: map['deliveryMode'] == 'notification'
          ? NoteDeliveryMode.notification
          : NoteDeliveryMode.call,
      monthlyDay: (map['monthlyDay'] as num?)?.toInt(),
      alarmId: map['alarmId'] as int,
      ringtonePath: map['ringtonePath'] as String?,
      snoozeDuration: map['snoozeDuration'] as int?,
      repeatDays: map['repeatDays'] != null
          ? List<int>.from(jsonDecode(map['repeatDays'] as String))
          : null,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: DateTime.parse(map['updatedAt'] as String),
      isPinned: (map['isPinned'] as int?) == 1,
      alarmSyncState:
          AlarmSyncState.fromStorage(map['alarmSyncState'] as String?),
      alarmSyncUpdatedAt: map['alarmSyncUpdatedAt'] != null
          ? DateTime.tryParse(map['alarmSyncUpdatedAt'] as String)
          : null,
      alarmSyncError: map['alarmSyncError'] as String?,
      snoozeUntil: map['snoozeUntil'] != null
          ? DateTime.tryParse(map['snoozeUntil'] as String)
          : null,
      snoozeAlarmId: (map['snoozeAlarmId'] as num?)?.toInt(),
      snoozeAsNotification: map['snoozeAsNotification'] == 1,
      colorPalette: map['colorPalette'] as String?,
      titleColorPalette: map['titleColorPalette'] as String?,
      readerVoiceName: map['readerVoiceName'] as String?,
      readerVoiceLocale: map['readerVoiceLocale'] as String?,
    );
  }

  /// Create a copy with updated fields
  NoteModel copyWith({
    String? id,
    String? title,
    String? textContent,
    bool clearTextContent = false,
    String? voiceNotePath,
    List<String>? voiceNotePaths,
    bool clearVoiceNotePath = false,
    String? audioFilePath,
    bool clearAudioFilePath = false,
    List<String>? imagePaths,
    bool clearImagePaths = false,
    List<String>? videoPaths,
    bool clearVideoPaths = false,
    List<String>? links,
    bool clearLinks = false,
    String? contactId,
    String? contactName,
    String? contactImagePath,
    bool clearContactImagePath = false,
    String? notificationAvatarPath,
    bool clearNotificationAvatarPath = false,
    DateTime? alarmTime,
    bool? isEnabled,
    NoteDeliveryMode? deliveryMode,
    int? monthlyDay,
    bool clearMonthlyDay = false,
    int? alarmId,
    String? ringtonePath,
    bool clearRingtonePath = false,
    int? snoozeDuration,
    bool clearSnoozeDuration = false,
    List<int>? repeatDays,
    bool clearRepeatDays = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isPinned,
    AlarmSyncState? alarmSyncState,
    DateTime? alarmSyncUpdatedAt,
    bool clearAlarmSyncUpdatedAt = false,
    String? alarmSyncError,
    bool clearAlarmSyncError = false,
    DateTime? snoozeUntil,
    bool clearSnoozeUntil = false,
    int? snoozeAlarmId,
    bool clearSnoozeAlarmId = false,
    bool? snoozeAsNotification,
    String? colorPalette,
    bool clearColorPalette = false,
    String? titleColorPalette,
    String? readerVoiceName,
    String? readerVoiceLocale,
    bool clearReaderVoice = false,
    bool clearTitleColorPalette = false,
  }) {
    return NoteModel(
      id: id ?? this.id,
      title: title ?? this.title,
      textContent: clearTextContent ? null : (textContent ?? this.textContent),
      voiceNotePath:
          clearVoiceNotePath ? null : (voiceNotePath ?? this.voiceNotePath),
      voiceNotePaths: clearVoiceNotePath
          ? const []
          : (voiceNotePaths ?? this.voiceNotePaths),
      audioFilePath:
          clearAudioFilePath ? null : (audioFilePath ?? this.audioFilePath),
      imagePaths: clearImagePaths ? null : (imagePaths ?? this.imagePaths),
      videoPaths: clearVideoPaths ? null : (videoPaths ?? this.videoPaths),
      links: clearLinks ? null : (links ?? this.links),
      contactId: contactId ?? this.contactId,
      contactName: contactName ?? this.contactName,
      contactImagePath: clearContactImagePath
          ? null
          : (contactImagePath ?? this.contactImagePath),
      notificationAvatarPath: clearNotificationAvatarPath
          ? null
          : (notificationAvatarPath ?? this.notificationAvatarPath),
      alarmTime: alarmTime ?? this.alarmTime,
      isEnabled: isEnabled ?? this.isEnabled,
      deliveryMode: deliveryMode ?? this.deliveryMode,
      monthlyDay: clearMonthlyDay ? null : (monthlyDay ?? this.monthlyDay),
      alarmId: alarmId ?? this.alarmId,
      ringtonePath:
          clearRingtonePath ? null : (ringtonePath ?? this.ringtonePath),
      snoozeDuration:
          clearSnoozeDuration ? null : (snoozeDuration ?? this.snoozeDuration),
      repeatDays: clearRepeatDays ? null : (repeatDays ?? this.repeatDays),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isPinned: isPinned ?? this.isPinned,
      alarmSyncState: alarmSyncState ?? this.alarmSyncState,
      alarmSyncUpdatedAt: clearAlarmSyncUpdatedAt
          ? null
          : (alarmSyncUpdatedAt ?? this.alarmSyncUpdatedAt),
      alarmSyncError:
          clearAlarmSyncError ? null : (alarmSyncError ?? this.alarmSyncError),
      snoozeUntil: clearSnoozeUntil ? null : (snoozeUntil ?? this.snoozeUntil),
      snoozeAlarmId:
          clearSnoozeAlarmId ? null : (snoozeAlarmId ?? this.snoozeAlarmId),
      snoozeAsNotification: !clearSnoozeUntil &&
          !clearSnoozeAlarmId &&
          (snoozeAsNotification ?? this.snoozeAsNotification),
      colorPalette:
          clearColorPalette ? null : (colorPalette ?? this.colorPalette),
      titleColorPalette: clearTitleColorPalette
          ? null
          : (titleColorPalette ?? this.titleColorPalette),
      readerVoiceName:
          clearReaderVoice ? null : readerVoiceName ?? this.readerVoiceName,
      readerVoiceLocale:
          clearReaderVoice ? null : readerVoiceLocale ?? this.readerVoiceLocale,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NoteModel &&
        other.id == id &&
        other.title == title &&
        other.textContent == textContent &&
        other.voiceNotePath == voiceNotePath &&
        listEquals(other.voiceNotePaths, voiceNotePaths) &&
        other.audioFilePath == audioFilePath &&
        listEquals(other.imagePaths, imagePaths) &&
        listEquals(other.videoPaths, videoPaths) &&
        listEquals(other.links, links) &&
        other.contactId == contactId &&
        other.contactName == contactName &&
        other.contactImagePath == contactImagePath &&
        other.notificationAvatarPath == notificationAvatarPath &&
        other.alarmTime == alarmTime &&
        other.isEnabled == isEnabled &&
        other.deliveryMode == deliveryMode &&
        other.monthlyDay == monthlyDay &&
        other.alarmId == alarmId &&
        other.ringtonePath == ringtonePath &&
        other.snoozeDuration == snoozeDuration &&
        listEquals(other.repeatDays, repeatDays) &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt &&
        other.isPinned == isPinned &&
        other.alarmSyncState == alarmSyncState &&
        other.alarmSyncUpdatedAt == alarmSyncUpdatedAt &&
        other.alarmSyncError == alarmSyncError &&
        other.snoozeUntil == snoozeUntil &&
        other.snoozeAlarmId == snoozeAlarmId &&
        other.snoozeAsNotification == snoozeAsNotification &&
        other.colorPalette == colorPalette &&
        other.titleColorPalette == titleColorPalette &&
        other.readerVoiceName == readerVoiceName &&
        other.readerVoiceLocale == readerVoiceLocale;
  }

  @override
  int get hashCode => Object.hashAll([
        id,
        title,
        textContent,
        voiceNotePath,
        Object.hashAll(voiceNotePaths),
        audioFilePath,
        imagePaths == null ? null : Object.hashAll(imagePaths!),
        videoPaths == null ? null : Object.hashAll(videoPaths!),
        links == null ? null : Object.hashAll(links!),
        contactId,
        contactName,
        contactImagePath,
        notificationAvatarPath,
        alarmTime,
        isEnabled,
        deliveryMode,
        monthlyDay,
        alarmId,
        ringtonePath,
        snoozeDuration,
        repeatDays == null ? null : Object.hashAll(repeatDays!),
        createdAt,
        updatedAt,
        isPinned,
        alarmSyncState,
        alarmSyncUpdatedAt,
        alarmSyncError,
        snoozeUntil,
        snoozeAlarmId,
        snoozeAsNotification,
        colorPalette,
        titleColorPalette,
        readerVoiceName,
        readerVoiceLocale,
      ]);

  @override
  String toString() {
    return 'NoteModel(id: $id, alarmId: $alarmId, isEnabled: $isEnabled, syncState: ${alarmSyncState.storageValue}, colorPalette: $colorPalette)';
  }
}
