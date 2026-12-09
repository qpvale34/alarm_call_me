import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class PastNotesView extends StatelessWidget {
  const PastNotesView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<NoteCubit, NoteState>(
      buildWhen: (previous, current) {
        if (current is NoteLoaded) {
          if (previous is NoteLoaded) {
            return previous.listVersion != current.listVersion;
          }
          return true;
        }
        return current is NoteLoading || current is NoteInitial;
      },
      builder: (context, state) {
        if (state is NoteLoading) {
          return const Center(child: CircularProgressIndicator());
        }

        final pastNotes = context.read<NoteCubit>().pastNotes;

        return SafeArea(
          child: NoteListContent(
            notes: pastNotes,
            isActiveTab: false,
            emptyMessage: trOrFallback(
              'note.pastEmptyTitle',
              'Geçmiş Not Yok',
            ),
            emptyDescription: trOrFallback(
              'note.pastEmptySubtitle',
              'Henüz tamamlanmış bir notunuz yok.',
            ),
          ),
        );
      },
    );
  }
}
