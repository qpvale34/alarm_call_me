/// Safety budgets applied before parsing, KDF, file allocation, or DB writes.
class BackupLimits {
  static const maxPlaintextBytes = 50 * 1024 * 1024;
  static const maxEnvelopeBytes = 70 * 1024 * 1024;
  static const maxNotes = 10000;
  static const maxMediaEntries = 2000;
  static const maxMediaBytes = 45 * 1024 * 1024;
  static const maxMediaEntryBytes = 25 * 1024 * 1024;
  static const maxPlainJsonBytes = maxPlaintextBytes;

  /// Preflights the padded standard base64 produced by v1 backup exports.
  static int decodedBase64Length(String value) {
    if (value.length % 4 != 0) throw const FormatException();
    final padding = value.endsWith('==') ? 2 : (value.endsWith('=') ? 1 : 0);
    return value.length ~/ 4 * 3 - padding;
  }
}
