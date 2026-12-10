import 'dart:async';

import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class SearchNotesView extends StatefulWidget {
  final bool shouldAutoFocus;

  const SearchNotesView({
    super.key,
    this.shouldAutoFocus = false,
  });

  @override
  State<SearchNotesView> createState() => _SearchNotesViewState();
}

class _SearchNotesViewState extends State<SearchNotesView> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  String _searchQuery = '';
  Timer? _debounce;
  int? _cachedListVersion;
  String? _cachedQuery;
  List<NoteModel>? _cachedFilteredNotes;
  final Map<String, String> _searchableTextCache = <String, String>{};

  static DateFormat _makeDateFormat(String pattern) {
    try {
      return DateFormat(pattern, 'tr_TR');
    } catch (_) {
      return DateFormat(pattern);
    }
  }

  static final DateFormat _dfShort = _makeDateFormat('d MMM, HH:mm');
  static final DateFormat _dfLong = _makeDateFormat('d MMMM, HH:mm');
  static final DateFormat _dfNumericDot = _makeDateFormat('dd.MM.yyyy HH:mm');
  static final DateFormat _dfNumericSlash = _makeDateFormat('dd/MM/yyyy HH:mm');
  static final DateFormat _dfTimeOnly = _makeDateFormat('HH:mm');

  static const List<String> _weekdayNamesTr = <String>[
    'pazartesi',
    'sali',
    'carsamba',
    'persembe',
    'cuma',
    'cumartesi',
    'pazar',
  ];

  static const List<String> _weekdayNamesEn = <String>[
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
    'sunday',
  ];

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_onSearchChanged);

    if (widget.shouldAutoFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _searchFocusNode.requestFocus();
        }
      });
    }
  }

  void _onSearchChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      setState(() {
        _searchQuery = _searchController.text;
      });
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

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
        final allNotes = context.read<NoteCubit>().notes;
        final queryLower = _searchQuery.trim().toLowerCase();
        final listVersion = state is NoteLoaded ? state.listVersion : -1;
        final filteredNotes = _filterNotes(
          allNotes,
          queryLower,
          listVersion,
        );

        return SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(
                  left: 20,
                  right: 20,
                  top: 24,
                  bottom: 8,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).scaffoldBackgroundColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Theme.of(context).brightness == Brightness.dark
                            ? Colors.black.withValues(alpha: 0.3)
                            : Colors.black.withValues(alpha: 0.06),
                        offset: const Offset(0, 2),
                        blurRadius: 6,
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      decoration: InputDecoration(
                        hintText: trOrFallback(
                          'note.searchHint',
                          'Başlık, içerik veya kişi ara...',
                        ),
                        hintStyle: TextStyle(color: Colors.grey.shade400),
                        prefixIcon: const Icon(
                          Icons.search,
                          color: Colors.pinkAccent,
                        ),
                        suffixIcon: _searchQuery.isNotEmpty
                            ? IconButton(
                                icon: const Icon(
                                  Icons.clear,
                                  size: 20,
                                  color: Colors.grey,
                                ),
                                onPressed: () => _searchController.clear(),
                              )
                            : null,
                        border: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: NoteListContent(
                  notes: filteredNotes,
                  isActiveTab: true,
                  emptyMessage: _searchQuery.isEmpty
                      ? trOrFallback('note.emptyTitle', 'Henüz not yok')
                      : trOrFallback('note.searchNoResult', 'Sonuç Bulunamadı'),
                  emptyDescription: _searchQuery.isEmpty
                      ? trOrFallback(
                          'note.emptySubtitle',
                          'Yeni bir not eklemek için + butonuna dokunun',
                        )
                      : trOrFallback(
                          'note.searchEmptyPrompt',
                          'Aramak istediğiniz kelimeyi yazın',
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<NoteModel> _filterNotes(
    List<NoteModel> allNotes,
    String queryLower,
    int listVersion,
  ) {
    if (_cachedListVersion == listVersion &&
        _cachedQuery == queryLower &&
        _cachedFilteredNotes != null) {
      return _cachedFilteredNotes!;
    }

    if (_cachedListVersion != listVersion) {
      _searchableTextCache.clear();
    }

    final filteredNotes = queryLower.isEmpty
        ? allNotes
        : allNotes.where((note) {
            final searchableText = _searchableTextFor(note);
            return searchableText.contains(queryLower);
          }).toList();

    _cachedListVersion = listVersion;
    _cachedQuery = queryLower;
    _cachedFilteredNotes = filteredNotes;
    return filteredNotes;
  }

  String _searchableTextFor(NoteModel note) {
    final cacheKey = '${note.id}:${note.updatedAt.toIso8601String()}';
    return _searchableTextCache.putIfAbsent(
      cacheKey,
      () => _buildSearchableText(note),
    );
  }

  String _buildSearchableText(NoteModel note) {
    final displayTime = note.isRepeating
        ? (note.nextAlarmTime ?? note.alarmTime)
        : note.alarmTime;
    final parts = <String>[
      note.title,
      note.contactName,
      note.textContent ?? '',
      _dfShort.format(displayTime),
      _dfLong.format(displayTime),
      _dfNumericDot.format(displayTime),
      _dfNumericSlash.format(displayTime),
      _dfTimeOnly.format(displayTime),
    ];

    if (note.isRepeating) {
      parts.addAll(<String>[
        'tekrar',
        'yinelenen',
        'repeat',
        'recurring',
        ..._repeatKeywords(note.repeatDays),
      ]);
    }

    return parts
        .where((part) => part.trim().isNotEmpty)
        .join(' ')
        .toLowerCase();
  }

  List<String> _repeatKeywords(List<int>? repeatDays) {
    final type = RepeatUtils.repeatType(repeatDays);
    switch (type) {
      case 'daily':
        return const <String>['daily', 'gunluk', 'her gun', 'every day'];
      case 'monthly':
        return const <String>[
          'monthly',
          'aylik',
          'her ay',
          'every month',
          'شهري'
        ];
      case 'weekly':
        final dayKeywords = <String>[];
        for (final day in repeatDays ?? const <int>[]) {
          if (day >= 0 && day < _weekdayNamesTr.length) {
            dayKeywords.add(_weekdayNamesTr[day]);
            dayKeywords.add(_weekdayNamesEn[day]);
          }
        }
        return <String>['weekly', 'haftalik', 'her hafta', ...dayKeywords];
      default:
        return const <String>[];
    }
  }
}
