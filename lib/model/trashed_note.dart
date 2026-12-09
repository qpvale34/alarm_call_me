import 'dart:convert';
import 'package:clock_analog/model/note_model.dart';

class TrashedNote {
  const TrashedNote({required this.note, required this.deletedAt});
  final NoteModel note;
  final DateTime deletedAt;
  static const retention = Duration(days: 30);

  DateTime get expiresAt => deletedAt.add(retention);

  Map<String, Object?> toMap() => {
        'id': note.id,
        'payload': jsonEncode(note.toMap()),
        'deletedAt': deletedAt.toUtc().toIso8601String(),
      };

  factory TrashedNote.fromMap(Map<String, Object?> row) => TrashedNote(
        note: NoteModel.fromMap(Map<String, dynamic>.from(
            jsonDecode(row['payload'] as String) as Map)),
        deletedAt: DateTime.parse(row['deletedAt'] as String),
      );
}
