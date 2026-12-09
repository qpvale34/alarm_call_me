import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock_analog/services/backup_limits.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter/foundation.dart' show compute;

class BackupCipherService {
  static const format = 'notecaller_backup_v1';
  static const argonMemory = 64 * 1024;
  static const argonIterations = 3;
  static const argonParallelism = 1;
  static const maxPlaintextBytes = BackupLimits.maxPlaintextBytes;
  static const maxEnvelopeBytes = BackupLimits.maxEnvelopeBytes;

  Future<Uint8List> encrypt(Uint8List plaintext, String password) async {
    if (password.length < 8) {
      throw ArgumentError('Yedek parolası en az 8 karakter olmalıdır.');
    }
    if (plaintext.length > maxPlaintextBytes) {
      throw StateError('Yedek boyutu güvenli sınırı aşıyor.');
    }
    return compute(_encryptBackup, (plaintext, password));
  }

  Future<Uint8List> decrypt(Uint8List encryptedBytes, String password) async {
    if (encryptedBytes.length > maxEnvelopeBytes) {
      throw const FormatException('Yedek zarfı güvenli sınırı aşıyor.');
    }
    if (password.length < 8) throw ArgumentError('Yedek parolası geçersiz.');
    return compute(_decryptBackup, (encryptedBytes, password));
  }
}

Future<Uint8List> _encryptBackup((Uint8List, String) input) async {
  final (plaintext, password) = input;
  final random = Random.secure();
  final salt = List<int>.generate(16, (_) => random.nextInt(256));
  final nonce = List<int>.generate(12, (_) => random.nextInt(256));
  final key = await _deriveKey(password, salt);
  final box = await AesGcm.with256bits().encrypt(
    plaintext,
    secretKey: key,
    nonce: nonce,
  );
  return utf8.encode(jsonEncode({
    'format': BackupCipherService.format,
    'kdf': 'argon2id',
    'memoryKiB': BackupCipherService.argonMemory,
    'iterations': BackupCipherService.argonIterations,
    'parallelism': BackupCipherService.argonParallelism,
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
    'ciphertext': base64Encode(box.cipherText),
    'mac': base64Encode(box.mac.bytes),
  }));
}

Future<Uint8List> _decryptBackup((Uint8List, String) input) async {
  final (encryptedBytes, password) = input;
  final Object? envelope;
  try {
    envelope = jsonDecode(utf8.decode(encryptedBytes));
  } on FormatException {
    throw const FormatException('Yedek zarfı geçersiz.');
  }
  if (envelope is! Map<String, dynamic> ||
      envelope['format'] != BackupCipherService.format ||
      envelope['kdf'] != 'argon2id' ||
      envelope['memoryKiB'] is! int ||
      envelope['memoryKiB'] != BackupCipherService.argonMemory ||
      envelope['iterations'] is! int ||
      envelope['iterations'] != BackupCipherService.argonIterations ||
      envelope['parallelism'] is! int ||
      envelope['parallelism'] != BackupCipherService.argonParallelism) {
    throw const FormatException('Desteklenmeyen yedek biçimi.');
  }

  final salt = _decodeEnvelopeField(envelope, 'salt', exactLength: 16);
  final nonce = _decodeEnvelopeField(envelope, 'nonce', exactLength: 12);
  final mac = _decodeEnvelopeField(envelope, 'mac', exactLength: 16);
  final cipherText = _decodeEnvelopeField(envelope, 'ciphertext');
  final key = await _deriveKey(password, salt);
  try {
    final plaintext = await AesGcm.with256bits().decrypt(
      SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
      secretKey: key,
    );
    return plaintext is Uint8List ? plaintext : Uint8List.fromList(plaintext);
  } on SecretBoxAuthenticationError {
    throw StateError('Yedek parolası yanlış veya dosya değiştirilmiş.');
  }
}

Uint8List _decodeEnvelopeField(
  Map<String, dynamic> envelope,
  String name, {
  int? exactLength,
}) {
  try {
    final value = envelope[name];
    if (value is! String) throw const FormatException();
    final length = BackupLimits.decodedBase64Length(value);
    if (length > BackupLimits.maxPlaintextBytes ||
        (exactLength != null && length != exactLength)) {
      throw const FormatException();
    }
    final bytes = base64Decode(value);
    if (bytes.length != length) throw const FormatException();
    return bytes;
  } on FormatException {
    throw FormatException('Yedek alanı geçersiz: $name');
  }
}

Future<SecretKey> _deriveKey(String password, List<int> salt) {
  return const DartArgon2id(
    parallelism: BackupCipherService.argonParallelism,
    memory: BackupCipherService.argonMemory,
    iterations: BackupCipherService.argonIterations,
    hashLength: 32,
  ).deriveKey(
    secretKey: SecretKey(utf8.encode(password)),
    nonce: salt,
  );
}
