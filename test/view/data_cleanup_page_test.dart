import 'dart:async';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/app_cleanup_service.dart';
import 'package:clock_analog/view/settings_view/data_cleanup_page.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeNoteCubit extends NoteCubit {
  _FakeNoteCubit() : super();

  @override
  List<NoteModel> get notes => const <NoteModel>[];
}

class _FakeCleanupService extends AppCleanupService {
  _FakeCleanupService({this.result});

  final Future<CleanupResult>? result;
  int deleteNotesCalls = 0;

  @override
  Future<CleanupResult> deleteAllNotes(NoteCubit cubit) async {
    deleteNotesCalls++;
    return await (result ??
        Future<CleanupResult>.value(
          const CleanupResult(deletedCount: 2, failedCount: 0),
        ));
  }
}

Widget _app(DataCleanupPage page) => MaterialApp(home: page);

void main() {
  late _FakeNoteCubit noteCubit;

  setUp(() {
    noteCubit = _FakeNoteCubit();
    addTearDown(noteCubit.close);
  });

  testWidgets('cleanup button uses an opaque tint over the settings surface', (
    tester,
  ) async {
    const background = Color(0xFFE0E5EC);
    final colors = ColorScheme.fromSeed(seedColor: Colors.pinkAccent);
    await tester.pumpWidget(
      NeumorphicTheme(
        theme: const NeumorphicThemeData(baseColor: Colors.black),
        child: MaterialApp(
          theme: ThemeData(
            scaffoldBackgroundColor: background,
            colorScheme: colors,
          ),
          home: DataCleanupPage(
            cleanupService: _FakeCleanupService(),
            noteCubit: noteCubit,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final expected = Color.alphaBlend(
      colors.error.withValues(alpha: 0.10),
      background,
    );
    final button = tester.widget<NeumorphicButton>(
      find.byKey(const Key('cleanup_delete_notes_btn')),
    );
    expect(button.style?.color, expected);
  });

  testWidgets('cancel leaves notes untouched', (tester) async {
    final service = _FakeCleanupService();
    await tester.pumpWidget(
      _app(DataCleanupPage(cleanupService: service, noteCubit: noteCubit)),
    );

    await tester.tap(find.byKey(const Key('cleanup_delete_notes_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cleanup_cancel_btn')));
    await tester.pumpAndSettle();
    expect(service.deleteNotesCalls, 0);
  });

  testWidgets('confirmation calls the note cleanup operation', (tester) async {
    final service = _FakeCleanupService();
    await tester.pumpWidget(
      _app(DataCleanupPage(cleanupService: service, noteCubit: noteCubit)),
    );

    await tester.tap(find.byKey(const Key('cleanup_delete_notes_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cleanup_confirm_delete_btn')));
    await tester.pumpAndSettle();
    expect(service.deleteNotesCalls, 1);
  });
  testWidgets('confirmed action disables repeated taps while backend is busy', (
    tester,
  ) async {
    final completer = Completer<CleanupResult>();
    final service = _FakeCleanupService(result: completer.future);
    await tester.pumpWidget(
      _app(DataCleanupPage(cleanupService: service, noteCubit: noteCubit)),
    );

    await tester.tap(find.byKey(const Key('cleanup_delete_notes_btn')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cleanup_confirm_delete_btn')));
    await tester.pump();

    final button = tester.widget<NeumorphicButton>(
      find.byKey(const Key('cleanup_delete_notes_btn')),
    );
    expect(button.onPressed, isNull);
    expect(service.deleteNotesCalls, 1);

    completer.complete(const CleanupResult(deletedCount: 1, failedCount: 0));
    await tester.pumpAndSettle();
  });
}
