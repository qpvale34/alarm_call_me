import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/trashed_note.dart';
import 'package:clock_analog/view_model/database_helper/note_db_helper.dart';

mixin MemoryTrashSupport on NoteDbHelper {
  final Map<String, TrashedNote> trash = {};
  @override
  Future<bool> moveToTrash(NoteModel note, {DateTime? deletedAt}) async {
    if (await getById(note.id) == null) return false;
    trash[note.id] =
        TrashedNote(note: note, deletedAt: deletedAt ?? DateTime.now());
    await delete(note.id);
    return true;
  }

  @override
  Future<List<TrashedNote>> getTrash() async => trash.values.toList();
  @override
  Future<TrashedNote?> getTrashEntry(String id) async => trash[id];
  @override
  Future<bool> restoreFromTrash(String id, NoteModel restored) async {
    if (!trash.containsKey(id) || await getById(id) != null) return false;
    await insert(restored);
    trash.remove(id);
    return true;
  }

  @override
  Future<int> deleteTrashEntry(String id) async =>
      trash.remove(id) == null ? 0 : 1;
  @override
  Future<int> emptyTrash() async {
    final count = trash.length;
    trash.clear();
    return count;
  }

  @override
  Future<int> pruneExpiredTrash({DateTime? now}) async {
    final expired = trash.values
        .where((entry) => !entry.expiresAt.isAfter(now ?? DateTime.now()))
        .map((e) => e.note.id)
        .toList();
    for (final id in expired) {
      trash.remove(id);
    }
    return expired.length;
  }
}
