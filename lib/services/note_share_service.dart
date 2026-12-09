import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'dart:io';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:share_plus/share_plus.dart';

typedef NoteShareInvoker = Future<ShareResult> Function(ShareParams params);

/// Formats and shares any [NoteModel] (text, schedule, links, and optionally
/// attached photos, videos, voice notes, or audio files) via Android/iOS native
/// share sheets (WhatsApp, Telegram, Gmail, SMS, etc.).
class NoteShareService {
  final NoteShareInvoker _shareInvoker;

  NoteShareService({NoteShareInvoker? shareInvoker})
      : _shareInvoker = shareInvoker ?? SharePlus.instance.share;

  /// Returns existing local media files attached to [note].
  List<XFile> collectAttachedFiles(NoteModel note) {
    final paths = <String>[
      ...?note.imagePaths,
      ...?note.videoPaths,
      if (note.voiceNotePath != null && note.voiceNotePath!.trim().isNotEmpty)
        note.voiceNotePath!,
      if (note.audioFilePath != null && note.audioFilePath!.trim().isNotEmpty)
        note.audioFilePath!,
    ];

    final seen = <String>{};
    final result = <XFile>[];
    for (final raw in paths) {
      final path = raw.trim();
      if (path.isEmpty || !seen.add(path)) continue;
      final file = File(path);
      if (!file.existsSync()) continue;
      result.add(XFile(path, mimeType: _guessMimeType(path)));
    }
    return result;
  }

  /// Builds clean, human-readable share text suitable for WhatsApp, Telegram,
  /// SMS, and email.
  String formatShareText(
    NoteModel note, {
    String? localeTag,
  }) {
    final buffer = StringBuffer();
    final title = note.title.trim();
    if (title.isNotEmpty) {
      buffer.writeln('📌 $title');
    }

    final contact = note.contactName.trim();
    if (contact.isNotEmpty && contact.toLowerCase() != title.toLowerCase()) {
      buffer.writeln(
        '👤 ${trOrFallback('note.callerName', 'Arayan Kişi')}: $contact',
      );
    }

    final displayTime = note.hasPendingSnooze
        ? note.snoozeUntil!
        : note.isRepeating
            ? (note.nextAlarmTime ?? note.alarmTime)
            : note.alarmTime;
    final formattedTime = _formatDateTime(displayTime, localeTag: localeTag);
    final repeatSuffix = _repeatLabel(note.repeatDays);
    buffer.writeln(
      repeatSuffix != null
          ? '⏰ $formattedTime ($repeatSuffix)'
          : '⏰ $formattedTime',
    );

    final body = note.textContent?.trim();
    if (body != null && body.isNotEmpty) {
      buffer.writeln();
      buffer.writeln(body);
    }

    final links =
        note.links?.map((l) => l.trim()).where((l) => l.isNotEmpty).toList() ??
            const <String>[];
    if (links.isNotEmpty) {
      buffer.writeln();
      buffer.writeln('🔗 ${trOrFallback('call.links', 'Linkler')}:');
      for (final link in links) {
        buffer.writeln(link);
      }
    }

    return buffer.toString().trim();
  }

  /// Shares [note] via the system share sheet. When [includeMedia] is `true`,
  /// existing attached photos/videos/audio are sent alongside the formatted
  /// text; otherwise only formatted text is shared.
  Future<ShareResult> shareNote(
    NoteModel note, {
    bool includeMedia = true,
    String? localeTag,
  }) async {
    final text = formatShareText(note, localeTag: localeTag);
    final subject = note.title.trim().isNotEmpty
        ? note.title.trim()
        : trOrFallback('app.name', 'Not Asistanı');
    final files = includeMedia ? collectAttachedFiles(note) : const <XFile>[];

    if (files.isNotEmpty) {
      return _shareInvoker(
        ShareParams(
          text: text,
          subject: subject,
          title: subject,
          files: files,
        ),
      );
    }

    return _shareInvoker(
      ShareParams(
        text: text,
        subject: subject,
        title: subject,
      ),
    );
  }

  /// Smart UI entry point:
  /// - If [note] has no existing media attachments, opens the native share
  ///   sheet immediately in 1 tap.
  /// - If [note] has media attachments, presents a quick 2-option sheet so the
  ///   user chooses between "Text + Attachments" and "Text Only".
  static Future<void> promptAndShare(
    BuildContext context,
    NoteModel note, {
    NoteShareService? service,
    PremiumService? premiumService,
  }) async {
    if (!await ensurePremiumAccess(Navigator.of(context),
            service: premiumService) ||
        !context.mounted) {
      return;
    }
    HapticFeedback.selectionClick();
    final shareService = service ?? NoteShareService();
    final localeTag = EasyLocalization.of(context)?.locale.toString();
    final files = shareService.collectAttachedFiles(note);

    if (files.isEmpty) {
      try {
        await shareService.shareNote(
          note,
          includeMedia: false,
          localeTag: localeTag,
        );
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${trOrFallback('share.error', 'Not paylaşılamadı')}: $e',
              ),
              backgroundColor: Colors.red.shade700,
            ),
          );
        }
      }
      return;
    }

    final choice = await showModalBottomSheet<bool>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  trOrFallback('share.sheetTitle', 'Notu Paylaş'),
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const Key('share_with_media_option'),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1AE91E63),
                  child: Icon(Icons.perm_media, color: Colors.pinkAccent),
                ),
                title: Text(
                  trOrFallback(
                    'share.withMediaTitle',
                    'Metin + Medya Ekleriyle Paylaş',
                  ),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  trOrFallback(
                    'share.withMediaSubtitle',
                    '{count} ek dosya ile WhatsApp, Telegram vb. uygulamalara gönder',
                  ).replaceAll('{count}', '${files.length}'),
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => Navigator.pop(sheetCtx, true),
              ),
              ListTile(
                key: const Key('share_text_only_option'),
                leading: const CircleAvatar(
                  backgroundColor: Color(0x1A2196F3),
                  child: Icon(Icons.notes_rounded, color: Colors.blue),
                ),
                title: Text(
                  trOrFallback('share.textOnlyTitle', 'Yalnızca Metin Paylaş'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  trOrFallback(
                    'share.textOnlySubtitle',
                    'Başlık, tarih/saat, not metni ve bağlantıları gönder',
                  ),
                  style: const TextStyle(fontSize: 12),
                ),
                onTap: () => Navigator.pop(sheetCtx, false),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || !context.mounted) {
      return;
    }
    try {
      await shareService.shareNote(
        note,
        includeMedia: choice,
        localeTag: localeTag,
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${trOrFallback('share.error', 'Not paylaşılamadı')}: $e',
            ),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    }
  }

  static String _formatDateTime(DateTime time, {String? localeTag}) {
    try {
      return DateFormat('d MMM yyyy, HH:mm', localeTag).format(time);
    } catch (_) {
      return DateFormat('dd.MM.yyyy HH:mm').format(time);
    }
  }

  static String? _repeatLabel(List<int>? repeatDays) {
    final type = RepeatUtils.repeatType(repeatDays);
    switch (type) {
      case 'daily':
        return trOrFallback('note.repeatDaily', 'Günlük');
      case 'monthly':
        return trOrFallback('note.repeatMonthly', 'Aylık');
      case 'weekly':
        return trOrFallback('note.repeatWeekly', 'Haftalık');
      default:
        return null;
    }
  }

  static String _guessMimeType(String path) {
    switch (p.extension(path).toLowerCase()) {
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.png':
        return 'image/png';
      case '.webp':
        return 'image/webp';
      case '.gif':
        return 'image/gif';
      case '.mp4':
        return 'video/mp4';
      case '.mov':
        return 'video/quicktime';
      case '.mkv':
        return 'video/x-matroska';
      case '.m4a':
        return 'audio/mp4';
      case '.mp3':
        return 'audio/mpeg';
      case '.wav':
        return 'audio/wav';
      case '.ogg':
      case '.opus':
        return 'audio/ogg';
      case '.aac':
        return 'audio/aac';
      default:
        return 'application/octet-stream';
    }
  }
}
