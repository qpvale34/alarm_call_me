import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../common_widget/neumorphic_controls.dart';
import '../note_view/widgets/note_attachment_preview.dart';

enum _Source {
  active('note.active'),
  past('note.past'),
  search('note.searchTitle');

  const _Source(this.label);
  final String label;
}

class AttachmentPreviewPractice extends StatefulWidget {
  const AttachmentPreviewPractice({super.key, required this.onComplete});

  final VoidCallback onComplete;

  @override
  State<AttachmentPreviewPractice> createState() =>
      _AttachmentPreviewPracticeState();
}

class _AttachmentPreviewPracticeState extends State<AttachmentPreviewPractice> {
  static const _steps = {
    (_Source.active, NoteAttachmentKind.image),
    (_Source.active, NoteAttachmentKind.video),
    (_Source.past, NoteAttachmentKind.audio),
    (_Source.search, NoteAttachmentKind.link),
  };
  static const _sampleUrl = 'https://example.com';
  static const _sampleImage = 'assets/images/teacher.webp';

  _Source _source = _Source.active;
  final _practised = <(_Source, NoteAttachmentKind)>{};

  Future<void> _openPreview(NoteAttachmentKind kind) async {
    final source = _source;
    final past = source == _Source.past;
    var practised = kind == NoteAttachmentKind.image;
    var playing = false;
    var started = false;
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final media = switch (kind) {
            NoteAttachmentKind.image =>
              InteractiveViewer(child: Image.asset(_sampleImage, height: 160)),
            NoteAttachmentKind.video => ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColorFiltered(
                  colorFilter: ColorFilter.mode(
                    Colors.black.withValues(alpha: playing ? 0 : .28),
                    BlendMode.darken,
                  ),
                  child: Image.asset(_sampleImage,
                      width: 220, height: 110, fit: BoxFit.cover),
                ),
              ),
            NoteAttachmentKind.audio =>
              Text('tutorial.previewPractice.file'.tr()),
            NoteAttachmentKind.link => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton.icon(
                    key: const Key('practice_previews_open_link'),
                    onPressed: () => update(() => practised = true),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text(_sampleUrl),
                  ),
                  if (practised)
                    Text('tutorial.previewPractice.linkOpened'.tr()),
                ],
              ),
          };
          final playback = kind == NoteAttachmentKind.audio ||
              kind == NoteAttachmentKind.video;
          final playButton = IconButton(
            key: const Key('practice_previews_playback'),
            tooltip: (playing ? 'call.pause' : 'call.play').tr(),
            icon: Icon(playing
                ? (past ? Icons.pause : Icons.pause_circle)
                : (past ? Icons.play_arrow : Icons.play_circle)),
            onPressed: () => update(() {
              if (started && playing) practised = true;
              started = true;
              playing = !playing;
            }),
          );
          return AlertDialog(
            scrollable: true,
            title: Row(children: [
              Icon(past ? Icons.edit_note : kind.icon),
              const SizedBox(width: 8),
              Expanded(
                  child: Text((past ? 'note.editTitle' : kind.label).tr())),
              CloseButton(
                key: const Key('practice_previews_close'),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              if (past)
                Row(children: [
                  Icon(kind.icon),
                  const SizedBox(width: 8),
                  Expanded(child: media),
                  playButton,
                  IconButton(
                    tooltip: 'quickVoice.stop'.tr(),
                    icon: const Icon(Icons.stop),
                    onPressed: () => update(() {
                      if (started) practised = true;
                      playing = false;
                    }),
                  ),
                ])
              else ...[
                media,
                if (playback) playButton,
              ],
              if (playback) Text('tutorial.previewPractice.silent'.tr()),
            ]),
          );
        },
      ),
    );
    if (!mounted || !practised) return;
    setState(() => _practised.add((source, kind)));
    if (_practised.containsAll(_steps)) widget.onComplete();
  }

  @override
  Widget build(BuildContext context) {
    final past = _source == _Source.past;
    final theme = Theme.of(context);
    final next = _steps.where((step) => !_practised.contains(step)).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (next != null)
          Text(next.$1 == _source
              ? 'tutorial.previewPractice.${next.$2.name}'.tr()
              : 'tutorial.previewPractice.switchSource'
                  .tr(args: [next.$1.label.tr()])),
        Wrap(
          spacing: 8,
          children: [
            for (final source in _Source.values)
              ChoiceChip(
                key: Key('practice_previews_${source.name}'),
                label: Text(source.label.tr()),
                selected: source == _source,
                onSelected: (_) => setState(() => _source = source),
              ),
          ],
        ),
        Card(
          elevation: 1,
          margin: EdgeInsets.zero,
          child: InkWell(
            key: const Key('practice_previews_note'),
            borderRadius: BorderRadius.circular(12),
            onTap: past ? () => _openPreview(NoteAttachmentKind.audio) : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('tutorial.sample'.tr(),
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final kind in NoteAttachmentKind.values)
                        if (past)
                          Icon(kind.icon, size: 16)
                        else
                          NeumorphicIconButton(
                            buttonKey: Key('practice_previews_${kind.name}'),
                            icon: kind.icon,
                            iconColor: theme.colorScheme.primary,
                            tooltip: kind.label.tr(),
                            onPressed: () => _openPreview(kind),
                          ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
