import 'package:clock_analog/services/portable_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PortableBackupService export policy', () {
    test('allows payloads through the 50 MB boundary', () {
      expect(
        () => PortableBackupService.enforceEncryptedPayloadSize(
          PortableBackupService.maxEncryptedPayloadBytes,
        ),
        returnsNormally,
      );
    });

    test('rejects encrypted payloads larger than 50 MB', () {
      expect(
        () => PortableBackupService.enforceEncryptedPayloadSize(
          PortableBackupService.maxEncryptedPayloadBytes + 1,
        ),
        throwsA(isA<BackupTooLargeException>()),
      );
    });

    test('plain JSON export removes media and device file paths', () {
      final row = <String, dynamic>{
        'title': 'Gizli not',
        'deliveryMode': 'notification',
        'monthlyDay': 31,
        'repeatDays': '[-2]',
        'textContent': 'Sadece metin paylaşılabilir',
        'voiceNotePath': '/private/voice.aac',
        'audioFilePath': '/private/music.mp3',
        'contactImagePath': '/private/avatar.png',
        'notificationAvatarPath': '/private/notification.png',
        'ringtonePath': '/private/ring.mp3',
        'imagePaths': '["/private/image.jpg"]',
        'videoPaths': '["/private/video.mp4"]',
      };

      PortableBackupService.redactMediaFromPlainExport(row);

      expect(row['title'], 'Gizli not');
      expect(row['deliveryMode'], 'notification');
      expect(row['monthlyDay'], 31);
      expect(row['repeatDays'], '[-2]');
      expect(row['textContent'], 'Sadece metin paylaşılabilir');
      for (final key in [
        'voiceNotePath',
        'audioFilePath',
        'contactImagePath',
        'notificationAvatarPath',
        'ringtonePath',
        'imagePaths',
        'videoPaths',
      ]) {
        expect(row[key], isNull, reason: '$key must not leak into JSON');
      }
    });
  });
}
