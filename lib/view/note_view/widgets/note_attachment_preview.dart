import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/utils/note_web_link.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:path/path.dart' as p;
import 'package:video_player/video_player.dart';

enum NoteAttachmentKind {
  image(Icons.image_outlined, 'call.images'),
  video(Icons.videocam_outlined, 'call.videos'),
  audio(Icons.mic_none_rounded, 'call.voicePlay'),
  link(Icons.link_rounded, 'call.links');

  const NoteAttachmentKind(this.icon, this.label);
  final IconData icon;
  final String label;

  List<String> items(NoteModel note) {
    final paths = switch (this) {
      image => note.imagePaths ?? const <String>[],
      video => note.videoPaths ?? const <String>[],
      audio => [
          if (note.hasVoice) note.voiceNotePath!,
          if (note.hasAudioFile) note.audioFilePath!
        ],
      link => note.links ?? const <String>[],
    };
    return paths.where((p) => p.trim().isNotEmpty).toSet().toList();
  }
}

class NoteAttachmentPreview extends StatefulWidget {
  const NoteAttachmentPreview(
      {super.key, required this.kind, required this.items});

  final NoteAttachmentKind kind;
  final List<String> items;

  @override
  State<NoteAttachmentPreview> createState() => _NoteAttachmentPreviewState();
}

class _NoteAttachmentPreviewState extends State<NoteAttachmentPreview> {
  int _index = 0;
  String? _failedLink;

  @override
  Widget build(BuildContext context) {
    final item = widget.items[_index];
    final theme = Theme.of(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: 520, maxHeight: MediaQuery.sizeOf(context).height * .8),
        child: Neumorphic(
          style: NeumorphicStyle(
              depth: 8,
              intensity: .75,
              color: theme.scaffoldBackgroundColor,
              boxShape:
                  NeumorphicBoxShape.roundRect(BorderRadius.circular(26))),
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Icon(widget.kind.icon, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(widget.kind.label.tr(),
                      style: theme.textTheme.titleMedium)),
              CloseButton(onPressed: () => Navigator.pop(context)),
            ]),
            Flexible(
                child: KeyedSubtree(
                    key: ValueKey(item),
                    child: switch (widget.kind) {
                      NoteAttachmentKind.image => InteractiveViewer(
                          child: Image.file(File(item),
                              fit: BoxFit.contain,
                              cacheWidth: (MediaQuery.sizeOf(context).width *
                                      MediaQuery.devicePixelRatioOf(context))
                                  .ceil()
                                  .clamp(600, 1920),
                              errorBuilder: (_, __, ___) =>
                                  const _Unavailable())),
                      NoteAttachmentKind.link => SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                            TextButton.icon(
                                icon: const Icon(Icons.open_in_new),
                                label: Text(item,
                                    maxLines: 4,
                                    overflow: TextOverflow.ellipsis),
                                onPressed: () async {
                                  final opened = await openNoteWebLink(item);
                                  if (mounted) {
                                    setState(() =>
                                        _failedLink = opened ? null : item);
                                  }
                                }),
                            if (_failedLink == item)
                              Text('call.linkOpenError'.tr(),
                                  style: TextStyle(
                                      color: theme.colorScheme.error)),
                          ]),
                        ),
                      _ => _Playback(
                          path: item,
                          video: widget.kind == NoteAttachmentKind.video),
                    })),
            if (widget.items.length > 1)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton(
                    tooltip:
                        MaterialLocalizations.of(context).previousPageTooltip,
                    icon: const BackButtonIcon(),
                    onPressed:
                        _index == 0 ? null : () => setState(() => _index--)),
                Text('${_index + 1} / ${widget.items.length}'),
                IconButton(
                    tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                    icon: const RotatedBox(
                        quarterTurns: 2, child: BackButtonIcon()),
                    onPressed: _index + 1 == widget.items.length
                        ? null
                        : () => setState(() => _index++)),
              ]),
          ]),
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable();
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(16),
      child: Text('call.attachmentUnavailable'.tr()));
}

class _Playback extends StatefulWidget {
  const _Playback({required this.path, required this.video});
  final String path;
  final bool video;

  @override
  State<_Playback> createState() => _PlaybackState();
}

class _PlaybackState extends State<_Playback> {
  AudioPlayer? _audio;
  VideoPlayerController? _video;
  late final Future<void> _ready = _initialize();
  bool _failed = false;

  Future<void> _initialize() async {
    if (!await File(widget.path).exists()) throw const FileSystemException();
    if (!mounted) return;
    if (widget.video) {
      _video = VideoPlayerController.file(File(widget.path));
      await _video!.initialize();
    } else {
      _audio = AudioPlayer();
      await _audio!.setSource(DeviceFileSource(widget.path));
      if (mounted) await _audio!.setReleaseMode(ReleaseMode.stop);
    }
  }

  @override
  void dispose() {
    _audio?.dispose();
    _video?.dispose();
    super.dispose();
  }

  Widget _control(bool playing, Future<void> Function() toggle) {
    return IconButton(
        icon: Icon(playing ? Icons.pause_circle : Icons.play_circle),
        tooltip: (playing ? 'call.pause' : 'call.play').tr(),
        onPressed: () async {
          try {
            await toggle();
          } catch (_) {
            if (mounted) setState(() => _failed = true);
          }
        });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.hasError || _failed) return const _Unavailable();
        if (snapshot.connectionState != ConnectionState.done) {
          return const CircularProgressIndicator();
        }
        final video = _video;
        if (video != null) {
          return ValueListenableBuilder<VideoPlayerValue>(
              valueListenable: video,
              builder: (_, value, __) {
                if (value.hasError) return const _Unavailable();
                return Column(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                      child: AspectRatio(
                          aspectRatio: value.aspectRatio,
                          child: VideoPlayer(video))),
                  _control(value.isPlaying,
                      value.isPlaying ? video.pause : video.play),
                ]);
              });
        }
        final audio = _audio!;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Text(p.basename(widget.path),
              maxLines: 2, overflow: TextOverflow.ellipsis),
          StreamBuilder<PlayerState>(
              stream: audio.onPlayerStateChanged,
              initialData: audio.state,
              builder: (_, snapshot) {
                if (snapshot.hasError) return const _Unavailable();
                final playing = snapshot.data == PlayerState.playing;
                return _control(playing, playing ? audio.pause : audio.resume);
              }),
        ]);
      });
}
