import 'dart:convert';
import 'dart:typed_data';

import 'package:clock_analog/services/backup_cipher_service.dart';
import 'package:flutter_test/flutter_test.dart';

// Fixed v1 vector with independently generated Argon2id and AES-256-GCM data.
const _legacyEnvelope = <String, Object>{
  'format': 'notecaller_backup_v1',
  'kdf': 'argon2id',
  'memoryKiB': 65536,
  'iterations': 3,
  'parallelism': 1,
  'salt': 'AAECAwQFBgcICQoLDA0ODw==',
  'nonce': 'EBESExQVFhcYGRob',
  'ciphertext': 'eHNjWyH6zyp+SNo1EkYPiR0+qtbFqup8Aw==',
  'mac': 'cWAyg0umTqJQW2PqDQomiQ==',
};

Uint8List _encode(Map<String, Object> envelope) =>
    utf8.encode(jsonEncode(envelope));

void main() {
  group('BackupCipherService', () {
    final service = BackupCipherService();
    const password = 'guvenli-yedek-parolasi';
    final plaintext = utf8.encode('özel not ve medya özeti');

    test('round-trips encrypted portable backup data', () async {
      final encrypted = await service.encrypt(plaintext, password);
      expect(await service.decrypt(encrypted, password), plaintext);
      expect(utf8.decode(encrypted), isNot(contains('özel not')));
    });

    test('reads a legacy v1 envelope', () async {
      expect(
          await service.decrypt(_encode(_legacyEnvelope), password), plaintext);
    });

    test('rejects a wrong password', () async {
      await expectLater(
        service.decrypt(_encode(_legacyEnvelope), 'yanlis-parola'),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects a modified ciphertext', () async {
      final ciphertext = base64Decode(_legacyEnvelope['ciphertext'] as String);
      ciphertext[0] ^= 0x01;
      await expectLater(
        service.decrypt(
            _encode({
              ..._legacyEnvelope,
              'ciphertext': base64Encode(ciphertext),
            }),
            password),
        throwsA(isA<StateError>()),
      );
    });

    test('rejects truncated or non-JSON backup bytes', () async {
      await expectLater(
        service.decrypt(Uint8List.fromList([1, 2, 3, 4]), password),
        throwsA(isA<FormatException>()),
      );
    });

    test('rejects oversized envelope before KDF', () async {
      final oversized = Uint8List(BackupCipherService.maxEnvelopeBytes + 1);
      await expectLater(
        service.decrypt(oversized, password),
        throwsA(isA<FormatException>()),
      );
    });

    for (final (field, value) in <(String, Object)>[
      ('iterations', 99),
      ('memoryKiB', 65536.0),
      ('parallelism', 2),
      ('salt', 'AQEB'),
      ('nonce', 'AQEB'),
      ('mac', 'AQEB'),
      ('ciphertext', '%%%%'),
    ]) {
      test('rejects invalid $field before KDF', () async {
        await expectLater(
          service.decrypt(
              _encode({..._legacyEnvelope, field: value}), password),
          throwsA(isA<FormatException>()),
        );
      });
    }
  });
}
