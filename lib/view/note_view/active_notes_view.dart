import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/view/common_widget/note_content_info_banner.dart';
import 'package:clock_analog/view/common_widget/slogan_widget.dart';
import 'package:clock_analog/view/note_view/note_list_content.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';

class ActiveNotesView extends StatefulWidget {
  const ActiveNotesView({super.key});

  @override
  State<ActiveNotesView> createState() => _ActiveNotesViewState();
}

class _ActiveNotesViewState extends State<ActiveNotesView> {
  final _customization = VoiceCustomizationService();
  bool _manualInfoExpanded = false;
  late bool _alwaysShowInfo;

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

        final activeNotes = context.read<NoteCubit>().activeNotes;

        final hasNotes = activeNotes.isNotEmpty;
        final showExpandedInfo = _manualInfoExpanded || _alwaysShowInfo;
        final showEmptyOnboarding = !hasNotes && !showExpandedInfo;

        return SafeArea(
          child: Column(
            children: [
              _buildCompactHeader(
                context,
                activeCount: activeNotes.length,
                isExpanded: showExpandedInfo,
                alwaysOn: _alwaysShowInfo,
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
                              title: trOrFallback(
                                'note.infoBannerTitle',
                                'Notlarına ekleyebileceklerin:',
                              ),
                              showDismiss: !_alwaysShowInfo,
                              onDismiss: () {
                                setState(() => _manualInfoExpanded = false);
                              },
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
                              title: trOrFallback(
                                'note.infoBannerTitle',
                                'Notlarına ekleyebileceklerin:',
                              ),
                              showDismiss: false,
                            ),
                          )
                        : const SizedBox.shrink(),
              ),
              Expanded(
                child: NoteListContent(
                  notes: activeNotes,
                  isActiveTab: true,
                  emptyMessage: trOrFallback(
                    'note.activeEmptyTitle',
                    'Aktif Not Yok',
                  ),
                  emptyDescription: trOrFallback(
                    'note.activeEmptySubtitle',
                    'Yeni bir not ekleyerek başlayın.',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCompactHeader(
    BuildContext context, {
    required int activeCount,
    required bool isExpanded,
    required bool alwaysOn,
  }) {
    final bgColor = Theme.of(context).scaffoldBackgroundColor;
    final countLabel = trOrFallback(
      'homeHeader.activeCount',
      '{count} aktif',
    ).replaceAll('{count}', '$activeCount');

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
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
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    trOrFallback('homeHeader.brandTitle', 'Not Asistanı'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: Colors.pinkAccent,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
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
          if (!alwaysOn)
            Tooltip(
              message: trOrFallback(
                'homeHeader.infoTooltip',
                'Bilgilendirmeyi göster / gizle',
              ),
              child: NeumorphicButton(
                key: const Key('active_notes_info_toggle_btn'),
                onPressed: () {
                  if (VoiceCustomizationService().current.hapticsEnabled) {
                    HapticFeedback.selectionClick();
                  }
                  setState(() => _manualInfoExpanded = !_manualInfoExpanded);
                },
                style: NeumorphicStyle(
                  depth: isExpanded ? -2 : 2,
                  intensity: 0.55,
                  color: bgColor,
                  boxShape: const NeumorphicBoxShape.circle(),
                ),
                padding: const EdgeInsets.all(8),
                child: Icon(
                  isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.info_outline_rounded,
                  size: 19,
                  color: isExpanded ? Colors.pinkAccent : Colors.grey.shade700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
