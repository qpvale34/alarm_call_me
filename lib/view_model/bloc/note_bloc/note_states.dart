part of 'note_cubit.dart';

abstract class NoteState {}

class NoteInitial extends NoteState {}

class NoteMinuteConflict extends NoteState {}

class NoteLoading extends NoteState {}

class NoteLoaded extends NoteState {
  final List<NoteModel> notes;
  final int listVersion;
  NoteLoaded(this.notes, {this.listVersion = 0});
}

class NoteSaved extends NoteState {
  final NoteModel note;
  NoteSaved(this.note);
}

class NoteDeleted extends NoteState {
  final String noteId;
  NoteDeleted(this.noteId);
}

class NoteError extends NoteState {
  final String message;
  NoteError(this.message);
}
