import '../view_model/bloc/note_bloc/note_cubit.dart';

/// Outcome of a best-effort cleanup operation.
class CleanupResult {
  const CleanupResult({
    required this.deletedCount,
    required this.failedCount,
    this.errors = const <String>[],
  });

  final int deletedCount;
  final int failedCount;
  final List<String> errors;

  bool get succeeded => failedCount == 0;
}

/// Deletes user selected data through its owning application services.
class AppCleanupService {
  /// Deletes each note through NoteCubit's serialized alarm cleanup path.
  Future<CleanupResult> deleteAllNotes(NoteCubit cubit) async {
    if (!cubit.hasLoadedNotes) {
      return const CleanupResult(
        deletedCount: 0,
        failedCount: 1,
        errors: <String>['Notes are not loaded; cleanup was not started.'],
      );
    }
    final live = await deleteNoteIds(
      cubit.notes.map((note) => note.id),
      cubit.deleteNotePermanently,
    );
    try {
      final trashed = await cubit.emptyTrash();
      return CleanupResult(
        deletedCount: live.deletedCount + trashed,
        failedCount: live.failedCount,
        errors: live.errors,
      );
    } catch (error) {
      return CleanupResult(
        deletedCount: live.deletedCount,
        failedCount: live.failedCount + 1,
        errors: [...live.errors, 'Trash cleanup failed: $error'],
      );
    }
  }

  /// Applies sequentially, reporting every failed note id without stopping.
  Future<CleanupResult> deleteNoteIds(
    Iterable<String> noteIds,
    Future<bool> Function(String id) deleteNote,
  ) async {
    var deleted = 0;
    final errors = <String>[];
    for (final id in List<String>.of(noteIds)) {
      try {
        if (await deleteNote(id)) {
          deleted++;
        } else {
          errors.add('$id: deletion failed');
        }
      } catch (error) {
        errors.add('$id: $error');
      }
    }
    return CleanupResult(
      deletedCount: deleted,
      failedCount: errors.length,
      errors: List.unmodifiable(errors),
    );
  }
}
