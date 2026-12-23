import 'package:clock_analog/res/app_themes.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/home_view/notes_banner.dart';
import 'package:clock_analog/services/app_update_service.dart';
import 'package:clock_analog/view/home_view/app_update_notice.dart';
import 'package:clock_analog/view/note_view/active_notes_view.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/note_reveal.dart';
import 'package:clock_analog/view/note_view/past_notes_view.dart';
import 'package:clock_analog/view/note_view/search_notes_view.dart';
import 'package:clock_analog/view/settings_view/settings_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/bloc/theme_bloc/theme_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/material.dart';

class HomeScreen extends StatefulWidget {
  final int initialIndex;
  const HomeScreen({super.key, this.initialIndex = 0});
  @override
  HomeScreenState createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late int _currentIndex;
  NoteReveal? _reveal;

  void showActiveTab() {
    if (!mounted) return;
    if (_currentIndex == 0 && _reveal == null) return;
    setState(() {
      _reveal = null;
      _currentIndex = 0;
      _builtTabIndexes.add(0);
    });
  }

  void revealNote(String id) {
    if (!mounted) return;
    final notes = context.read<NoteCubit>();
    final active = notes.activeNotes.any((note) => note.id == id);
    if (!active && !notes.pastNotes.any((note) => note.id == id)) return;
    setState(() {
      _currentIndex = active ? 0 : 1;
      _builtTabIndexes.add(_currentIndex);
      _reveal = NoteReveal(id);
    });
  }

  static const Color _activeColor = Color(0xFFF5A623);
  static const double _bottomNavPillHeight = 82;
  static const double _bottomNavOuterVerticalPadding = 10;
  static const double _fabGapAboveNav = 16;

  final Set<int> _builtTabIndexes = {0};
  final AppUpdateService _updateService = AppUpdateService.shared;

  static const List<_TabItem> _tabs = [
    _TabItem(
      icon: Icons.notifications_active_rounded,
      labelKey: 'note.active',
      fallbackLabel: 'Aktif',
    ),
    _TabItem(
      icon: Icons.history_rounded,
      labelKey: 'note.past',
      fallbackLabel: 'Geçmiş',
    ),
    _TabItem(
      icon: Icons.search_rounded,
      labelKey: 'note.searchTitle',
      fallbackLabel: 'Arama',
    ),
    _TabItem(
      icon: Icons.settings_rounded,
      labelKey: 'app.settings',
      fallbackLabel: 'Ayarlar',
    ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentIndex = widget.initialIndex;
    _builtTabIndexes.add(_currentIndex);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<NoteCubit>().loadNotes();
        _updateService.check();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final pending =
          _updateService.state.status == AppUpdateStatus.downloading ||
              _updateService.state.status == AppUpdateStatus.downloaded;
      _updateService.check(manual: pending);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialIndex != widget.initialIndex &&
        _currentIndex != widget.initialIndex) {
      setState(() {
        _reveal = null;
        _currentIndex = widget.initialIndex;
        _builtTabIndexes.add(_currentIndex);
      });
    }
  }

  void _onTabSelected(int index) {
    if (_currentIndex == index) {
      return;
    }
    setState(() {
      _reveal = null;
      _currentIndex = index;
      _builtTabIndexes.add(index);
    });
  }

  Widget _buildTab(int index) {
    if (!_builtTabIndexes.contains(index)) {
      return const SizedBox.shrink();
    }

    switch (index) {
      case 0:
        return const ActiveNotesView();
      case 1:
        return const PastNotesView();
      case 2:
        return SearchNotesView(shouldAutoFocus: _currentIndex == 2);
      case 3:
        return const SettingsView();
      default:
        return const SizedBox.shrink();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ThemeCubit, AppThemeType>(
      builder: (context, themeType) {
        final appTheme = AppThemes.getTheme(themeType);
        final bgColor = appTheme.backgroundColor;
        final inactiveColor = Colors.grey.shade500;
        final browsing = _currentIndex == 0 || _currentIndex == 1;

        return Scaffold(
          backgroundColor: bgColor,
          body: RepaintBoundary(
            child: SafeArea(
              top: browsing,
              left: false,
              right: false,
              bottom: false,
              child: Column(children: [
                if (browsing)
                  AppUpdateNotice(
                    service: _updateService,
                    fallback: const NotesBanner(),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _currentIndex,
                    children: List.generate(
                      _tabs.length,
                      (index) => NoteRevealScope(
                        request: index == _currentIndex ? _reveal : null,
                        onReveal: revealNote,
                        onShowActiveTab: showActiveTab,
                        child: _buildTab(index),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
          bottomNavigationBar: RepaintBoundary(
            child: _buildIntegratedBottomNav(bgColor, inactiveColor),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          floatingActionButton: _currentIndex < 3
              ? Padding(
                  padding: const EdgeInsets.only(bottom: _fabGapAboveNav),
                  child: Tooltip(
                    message: trOrFallback(
                      'note.newTitle',
                      'Yeni Not',
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.pinkAccent,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.22),
                            offset: const Offset(0, 4),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          key: const Key('home_add_note_fab'),
                          customBorder: const CircleBorder(),
                          onTap: () async {
                            var deleted = false;
                            final id = await NoteEditorView.open(
                              Navigator.of(context),
                              onDeleted: () => deleted = true,
                            );
                            if (deleted) {
                              showActiveTab();
                              return;
                            }
                            if (id != null) revealNote(id);
                          },
                          child: Container(
                            width: 56,
                            height: 56,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFFFF7EB3), Color(0xFFFF3366)],
                              ),
                            ),
                            child: const Icon(
                              Icons.add,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              : null,
        );
      },
    );
  }

  Widget _buildIntegratedBottomNav(Color bgColor, Color inactiveColor) {
    final textScale = MediaQuery.textScalerOf(context).scale(12);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      color: bgColor,
      padding: const EdgeInsets.fromLTRB(
        12,
        _bottomNavOuterVerticalPadding,
        12,
        _bottomNavOuterVerticalPadding,
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: List.generate(_tabs.length, (index) {
            final tab = _tabs[index];
            final label = trOrFallback(tab.labelKey, tab.fallbackLabel);
            final isSelected = _currentIndex == index;

            return Expanded(
              child: Semantics(
                button: true,
                selected: isSelected,
                label: label,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: isSelected
                          ? [
                              BoxShadow(
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.45)
                                    : Colors.black.withValues(alpha: 0.12),
                                offset: const Offset(-2, -2),
                                blurRadius: 6,
                              ),
                              BoxShadow(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.05)
                                    : Colors.white.withValues(alpha: 0.8),
                                offset: const Offset(2, 2),
                                blurRadius: 6,
                              ),
                            ]
                          : [
                              BoxShadow(
                                color: isDark
                                    ? Colors.black.withValues(alpha: 0.25)
                                    : Colors.black.withValues(alpha: 0.06),
                                offset: const Offset(2, 2),
                                blurRadius: 4,
                              ),
                            ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => _onTabSelected(index),
                        child: SizedBox(
                          height: _bottomNavPillHeight,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: bgColor,
                                  borderRadius: BorderRadius.circular(14),
                                  boxShadow: isSelected
                                      ? [
                                          BoxShadow(
                                            color: isDark
                                                ? Colors.black
                                                    .withValues(alpha: 0.4)
                                                : Colors.black
                                                    .withValues(alpha: 0.1),
                                            offset: const Offset(-1, -1),
                                            blurRadius: 3,
                                          ),
                                          BoxShadow(
                                            color: isDark
                                                ? Colors.white
                                                    .withValues(alpha: 0.04)
                                                : Colors.white
                                                    .withValues(alpha: 0.7),
                                            offset: const Offset(1, 1),
                                            blurRadius: 3,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 250),
                                  child: Icon(
                                    tab.icon,
                                    key:
                                        ValueKey('${tab.labelKey}-$isSelected'),
                                    size: 20,
                                    color: isSelected
                                        ? _activeColor
                                        : inactiveColor,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 250),
                                style: TextStyle(
                                  fontSize: textScale > 18 ? 10 : 12,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color:
                                      isSelected ? _activeColor : inactiveColor,
                                ),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}

class _TabItem {
  final IconData icon;
  final String labelKey;
  final String fallbackLabel;

  const _TabItem({
    required this.icon,
    required this.labelKey,
    required this.fallbackLabel,
  });
}
