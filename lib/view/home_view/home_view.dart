import 'package:clock_analog/res/app_themes.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/home_view/notes_banner.dart';
import 'package:clock_analog/services/app_update_service.dart';
import 'package:clock_analog/view/home_view/app_update_notice.dart';
import 'package:clock_analog/view/note_view/active_notes_view.dart';
import 'package:clock_analog/view/note_view/note_editor_view.dart';
import 'package:clock_analog/view/note_view/past_notes_view.dart';
import 'package:clock_analog/view/note_view/search_notes_view.dart';
import 'package:clock_analog/view/settings_view/settings_view.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/view_model/bloc/theme_bloc/theme_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class HomeScreen extends StatefulWidget {
  final int initialIndex;
  const HomeScreen({super.key, this.initialIndex = 0});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  late int _currentIndex;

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

        return Scaffold(
          backgroundColor: bgColor,
          body: RepaintBoundary(
            child: Column(children: [
              if (_currentIndex == 0 || _currentIndex == 1)
                AppUpdateNotice(service: _updateService),
              Expanded(
                  child: IndexedStack(
                index: _currentIndex,
                children:
                    List.generate(_tabs.length, (index) => _buildTab(index)),
              )),
            ]),
          ),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_currentIndex == 0 || _currentIndex == 1) const NotesBanner(),
              RepaintBoundary(
                child: _buildIntegratedBottomNav(bgColor, inactiveColor),
              ),
            ],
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
                    child: Neumorphic(
                      style: const NeumorphicStyle(
                        depth: 4,
                        intensity: 0.7,
                        color: Colors.pinkAccent,
                        boxShape: NeumorphicBoxShape.circle(),
                      ),
                      child: InkWell(
                        key: const Key('home_add_note_fab'),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const NoteEditorView(),
                            ),
                          );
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
                )
              : null,
        );
      },
    );
  }

  Widget _buildIntegratedBottomNav(Color bgColor, Color inactiveColor) {
    final textScale = MediaQuery.textScalerOf(context).scale(12);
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
                  child: NeumorphicButton(
                    onPressed: () => _onTabSelected(index),
                    duration: const Duration(milliseconds: 250),
                    minDistance: -3,
                    style: NeumorphicStyle(
                      depth: isSelected ? -4 : 5,
                      intensity: isSelected ? 0.82 : 0.68,
                      color: bgColor,
                      boxShape: NeumorphicBoxShape.roundRect(
                        BorderRadius.circular(22),
                      ),
                    ),
                    padding: EdgeInsets.zero,
                    child: SizedBox(
                      height: _bottomNavPillHeight,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Neumorphic(
                            style: NeumorphicStyle(
                              depth: isSelected ? -2 : 2,
                              intensity: 0.45,
                              color: bgColor,
                              boxShape: NeumorphicBoxShape.roundRect(
                                BorderRadius.circular(14),
                              ),
                            ),
                            padding: const EdgeInsets.all(7),
                            child: AnimatedSwitcher(
                              duration: const Duration(milliseconds: 250),
                              child: Icon(
                                tab.icon,
                                key: ValueKey('${tab.labelKey}-$isSelected'),
                                size: 20,
                                color:
                                    isSelected ? _activeColor : inactiveColor,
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
                              color: isSelected ? _activeColor : inactiveColor,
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
