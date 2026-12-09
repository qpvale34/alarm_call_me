import 'dart:convert';
import 'dart:io';
import 'package:clock_analog/services/premium_service.dart';
import 'package:clock_analog/view/home_view/home_view.dart';
import 'package:clock_analog/view/note_view/search_notes_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/bloc/theme_bloc/theme_cubit.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Translations extends AssetLoader {
  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      jsonDecode(File('assets/translations/tr.json').readAsStringSync())
          as Map<String, dynamic>;
}

class _Notes extends NoteCubit {
  @override
  Future<void> loadNotes({bool showLoading = true}) async =>
      emit(NoteLoaded([]));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({'premium_unlocked': true});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('home_widget'), (_) async => true);
    await EasyLocalization.ensureInitialized();
    await PremiumService.instance.initialize();
  });
  testWidgets('notes home exposes create action and opens the search tab',
      (tester) async {
    final notes = _Notes();
    await tester.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('tr')],
      startLocale: const Locale('tr'),
      saveLocale: false,
      path: 'assets/translations',
      assetLoader: _Translations(),
      child: MultiBlocProvider(
          providers: [
            BlocProvider<NoteCubit>.value(value: notes),
            BlocProvider<ThemeCubit>(create: (_) => ThemeCubit()),
          ],
          child: Builder(
              builder: (context) => MaterialApp(
                    locale: context.locale,
                    supportedLocales: context.supportedLocales,
                    localizationsDelegates: context.localizationDelegates,
                    home: const HomeScreen(),
                  ))),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home_add_note_fab')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('note.searchTitle-false')));
    await tester.pumpAndSettle();
    expect(find.byType(SearchNotesView), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await notes.close();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
