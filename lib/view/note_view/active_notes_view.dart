import 'dart:async';

import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/note_content_info_banner.dart';
import 'package:clock_analog/view/common_widget/slogan_widget.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view/note_view/widgets/note_header_button.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class ActiveNotesView extends StatefulWidget {
  const ActiveNotesView({super.key});

  @override
  State<ActiveNotesView> createState() => _ActiveNotesViewState();
}

class _ActiveNotesViewState extends State<ActiveNotesView> {
  final _customization = VoiceCustomizationService();
  bool _manualInfoExpanded = false;
  late bool _alwaysShowInfo;
  bool _dismissedEmptyOnboarding = false;

  @override
  void initState() {
    super.initState();
    _alwaysShowInfo = _customization.current.showHomeInfoBanner;
    _customization.notifier.addListener(_onCustomizationChanged);
  }

  @override
  void dispose() {
    _customization.notifier.removeListener(_onCustomizationChanged);
    super.dispose();
  }

  void _onCustomizationChanged() {
    final alwaysShowInfo = _customization.current.showHomeInfoBanner;
    if (_alwaysShowInfo != alwaysShowInfo) {
      setState(() => _alwaysShowInfo = alwaysShowInfo);
    }
  }

  void _hideInfoBanner({required bool hasNotes}) {
    final shouldPersistAlwaysOff = _alwaysShowInfo;
    setState(() {
      _manualInfoExpanded = false;
      _alwaysShowInfo = false;
      if (!hasNotes) {
        _dismissedEmptyOnboarding = true;
      }
    });
    if (shouldPersistAlwaysOff) {
      unawaited(
        _customization.update(
          _customization.current.copyWith(showHomeInfoBanner: false),
        ),
      );
    }
  }

  void _toggleInfoBanner(
      {required bool hasNotes, required bool isInfoVisible}) {
    if (isInfoVisible) {
      _hideInfoBanner(hasNotes: hasNotes);
      return;
    }
    setState(() {
      _manualInfoExpanded = true;
      _dismissedEmptyOnboarding = false;
    });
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
        final cubit = context.read<NoteCubit>();
        if (state is NoteLoading ||
            (state is NoteInitial && !cubit.hasLoadedNotes)) {
          return const Center(child: CircularProgressIndicator());
        }

        final activeNotes = cubit.activeNotes;

        final hasNotes = activeNotes.isNotEmpty;
        final showExpandedInfo = _manualInfoExpanded || _alwaysShowInfo;
        final showEmptyOnboarding =
            !hasNotes && !showExpandedInfo && !_dismissedEmptyOnboarding;
        final isInfoVisible = showExpandedInfo || showEmptyOnboarding;

        return NoteListContent(
          notes: activeNotes,
          isActiveTab: true,
          emptyMessage: trOrFallback(
            'note.activeEmptyTitle',
            'Aktif Not Yok',
            context: context,
          ),
          emptyDescription: trOrFallback(
            'note.activeEmptySubtitle',
            'Yeni bir not ekleyerek başlayın.',
            context: context,
          ),
          headerBuilder: (layoutButtons) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildCompactHeader(
                context,
                layoutButtons: layoutButtons,
                activeCount: activeNotes.length,
                isExpanded: isInfoVisible,
                onToggleInfo: () => _toggleInfoBanner(
                  hasNotes: hasNotes,
                  isInfoVisible: isInfoVisible,
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: showExpandedInfo
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SloganWidget(),
                          Padding(
                            padding: const EdgeInsets.only(
                              left: 20,
                              right: 20,
                              top: 8,
                              bottom: 8,
                            ),
                            child: NoteContentInfoBanner(
                              showDismiss: true,
                              onDismiss: () =>
                                  _hideInfoBanner(hasNotes: hasNotes),
                            ),
                          ),
                        ],
                      )
                    : showEmptyOnboarding
                        ? Padding(
                            padding: const EdgeInsets.only(
                              left: 20,
                              right: 20,
                              top: 6,
                              bottom: 6,
                            ),
                            child: NoteContentInfoBanner(
                              showDismiss: true,
                              onDismiss: () =>
                                  _hideInfoBanner(hasNotes: hasNotes),
                            ),
                          )
                        : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompactHeader(
    BuildContext context, {
    required Widget layoutButtons,
    required int activeCount,
    required bool isExpanded,
    required VoidCallback onToggleInfo,
  }) {
    final countLabel = trOrFallback(
      'homeHeader.activeCount',
      '{count} aktif',
      context: context,
    ).replaceAll('{count}', '$activeCount');

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 4),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Colors.pinkAccent, Colors.deepOrange],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.phone_in_talk_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            // Let the count sit under the title on small screens. The three
            // buttons stay together and their touch targets never shrink.
            child: Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    trOrFallback('homeHeader.brandTitle', 'Not Asistanı',
                        context: context),
                    maxLines: 1,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.pinkAccent,
                    ),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.pinkAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    countLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Colors.pinkAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          Semantics(
            expanded: isExpanded,
            child: NoteHeaderButton(
              buttonKey: const Key('active_notes_info_toggle_btn'),
              tooltip: trOrFallback(
                'homeHeader.infoTooltip',
                'Bilgilendirmeyi göster / gizle',
                context: context,
              ),
              isSelected: isExpanded,
              icon: Icons.info_outline_rounded,
              selectedIcon: Icons.keyboard_arrow_up_rounded,
              onPressed: () {
                if (_customization.current.hapticsEnabled) {
                  HapticFeedback.selectionClick();
                }
                onToggleInfo();
              },
            ),
          ),
          layoutButtons,
        ],
      ),
    );
  }
}
