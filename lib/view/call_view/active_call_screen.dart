import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:alarm/alarm.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/audio_record_service.dart';
import 'package:clock_analog/services/call_notification_service.dart';
import 'package:clock_analog/services/call_occurrence_repository.dart';
import 'package:clock_analog/services/call_recordings.dart';
import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/note_web_link.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:clock_analog/view/call_view/widgets/call_exit_dialog.dart';
import 'package:clock_analog/view/common_widget/interactive_note_content.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:video_player/video_player.dart';
import 'package:youtube_player_flutter/youtube_player_flutter.dart';

/// Active call screen - shows when user answers the alarm call
class ActiveCallScreen extends StatefulWidget {
  final NoteModel note;
  final AlarmSettings alarmSettings;

  const ActiveCallScreen({
    super.key,
    required this.note,
    required this.alarmSettings,
  });

  @override
  State<ActiveCallScreen> createState() => _ActiveCallScreenState();
}

class _ActiveCallScreenState extends State<ActiveCallScreen>
    with TickerProviderStateMixin {
  final TtsService _ttsService = TtsService();
  final AudioRecordService _audioService = AudioRecordService();

  Timer? _callTimer;
  int _callDuration = 0;
  int _playbackId = 0;
  Completer<void>? _clipDone;
  bool _voicePaused = false;
  bool _isPlayingVoiceNote = false;
  bool _isPlayingAudioFile = false;
  bool _isReadingText = false;
  bool _isTtsPaused = false;
  bool _autoPlaybackStarted = false;
  bool _endingCall = false;
  late final Future<bool> _ringtoneStopped;
  int _currentMediaIndex = 0;

  VideoPlayerController? _videoController;
  bool _showMediaViewer = false;
  PageController? _mediaPageController;
  bool _isVideoInitialized = false;
  bool _isVideoPlaying = false;
  String? _currentVideoPath;

  YoutubePlayerController? _youtubeController;

  late AnimationController _bounceController;
  late AnimationController _glowController;
  late Animation<double> _bounceAnimation;
  late Animation<double> _glowAnimation;

  String _mediaViewerType = 'all';
  late String _liveTextContent;

  bool _active(int id) => mounted && !_endingCall && id == _playbackId;

  void _cancelPlayback() {
    _playbackId++;
    _finishClip();
  }

  void _finishClip() {
    final done = _clipDone;
    _clipDone = null;
    done?.complete();
  }

  Future<void> _playClip(String path, int id) async {
    if (!_active(id)) return;
    final done = _clipDone = Completer<void>();
    setState(() {
      _isReadingText = false;
      _isPlayingVoiceNote = true;
      _isPlayingAudioFile = false;
      _voicePaused = false;
    });
    await _audioService.play(path);
    if (!identical(_clipDone, done)) return;
    // A missing codec or unreadable file will not send a completion event.
    if (!_audioService.isPlaying) _finishClip();
    await done.future;
  }

  Future<void> _playRecordings(int id,
      {Future<void> Function(String)? say}) async {
    try {
      await playCallRecordings(
        paths: widget.note.allVoiceNotePaths,
        active: () => _active(id),
        exists: (path) => File(path).exists(),
        playToEnd: (path) => _playClip(path, id),
        announceCheck: say == null
            ? null
            : () => say(trOrFallback('call.checkingVoiceNotes',
                'Ses kaydı var mı diye kontrol ediyorum.')),
        announcePlayback: say == null
            ? null
            : () => say(trOrFallback(
                'call.playingVoiceNotes', 'Sesli notlarınızı oynatıyorum.')),
        announceMissing: say == null
            ? null
            : () => say(
                trOrFallback('call.noVoiceNotes', 'Ses kaydı bulunamadı.')),
      );
    } finally {
      if (_active(id)) setState(() => _isPlayingVoiceNote = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _liveTextContent = widget.note.textContent ?? '';
    _initAnimations();
    _startCallTimer();
    _setFullScreen();
    _ringtoneStopped = _stopRingtone();
    _audioService.setCompletionHandler(() {
      if (!mounted) return;
      if (_clipDone != null) {
        _finishClip();
        return;
      }
      setState(() {
        _voicePaused = false;
        _isPlayingVoiceNote = false;
        _isPlayingAudioFile = false;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        CallOccurrenceRepository().mark(
          widget.note,
          widget.alarmSettings,
          CallOccurrenceDisposition.answered,
        ),
      );
      unawaited(_acceptCallAndStartPlayback());
    });
  }

  Future<bool> _stopRingtone() async {
    try {
      await context
          .read<NoteCubit>()
          .stopAlarmForUserAction(widget.note, widget.alarmSettings.id);
      return true;
    } catch (error, stack) {
      AppLogger.error('Answered alarm stop failed', error, stack);
      return false;
    }
  }

  Future<void> _acceptCallAndStartPlayback() async {
    if (_autoPlaybackStarted) return;
    _autoPlaybackStarted = true;
    final span = PerformanceTrace.start(
      'active_call_to_playback_request',
      arguments: {'alarm_id': widget.alarmSettings.id},
    );
    try {
      unawaited(CallNotificationService.cleanupLegacyForAlarm(
          widget.alarmSettings.id));
      final preferences = await VoiceCustomizationService().load();
      if (mounted && !_endingCall && preferences.autoStartReadingOnAnswer) {
        unawaited(
          _startNotePlayback().catchError((Object error, StackTrace stack) {
            AppLogger.error('Automatic note playback failed', error, stack);
          }),
        );
      }
    } finally {
      span.end();
    }
  }

  void _initAnimations() {
    _bounceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);

    _bounceAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _bounceController, curve: Curves.easeInOut),
    );

    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 0.3, end: 0.8).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );
  }

  void _setFullScreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  void _startCallTimer() {
    _callTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _callDuration++;
        });
      }
    });
  }

  Future<void> _startNotePlayback() async {
    final id = _playbackId;
    if (!await _ringtoneStopped || !mounted || !_active(id)) return;
    final locale = EasyLocalization.of(context)?.locale.languageCode;
    final prefs = VoiceCustomizationService().current;
    final farewell =
        trOrFallback('voiceStudio.defaultFarewell', 'İyi günler dilerim.');
    final checkVoice = widget.note.hasTextToRead || widget.note.hasVoice;
    Future<void> say(String text) async {
      if (!_active(id)) return;
      setState(() => _isReadingText = true);
      await _ttsService.speak(text,
          localeCode: locale, noteVoice: widget.note.readerVoice);
    }

    try {
      if (widget.note.hasTextToRead || prefs.speakGreetingEnabled) {
        setState(() => _isReadingText = true);
        await _ttsService.speakConversation(
          text:
              widget.note.hasTextToRead ? _liveTextContent : widget.note.title,
          greeting: trOrFallback(
              'voiceStudio.defaultGreeting', 'Merhaba, not hatırlatmanız var.'),
          farewell: farewell,
          includeFarewell: !checkVoice,
          noteVoice: widget.note.readerVoice,
          localeCode: locale,
        );
      }
      if (!checkVoice || !_active(id)) return;
      await _playRecordings(id, say: say);
      if (prefs.speakGreetingEnabled) {
        await say(
            prefs.customFarewell.isEmpty ? farewell : prefs.customFarewell);
      }
    } finally {
      if (_active(id)) setState(() => _isReadingText = false);
    }
  }

  String _formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  Future<void> _endCall() async {
    _endingCall = true;
    _cancelPlayback();
    if (VoiceCustomizationService().current.hapticsEnabled) {
      HapticFeedback.heavyImpact();
    }
    final noteCubit = context.read<NoteCubit>();

    await _ttsService.stop();
    await _audioService.stop();
    unawaited(
        CallNotificationService.cleanupLegacyForAlarm(widget.alarmSettings.id));
    await noteCubit.stopAlarmForUserAction(
        widget.note, widget.alarmSettings.id);
    _videoController?.dispose();

    if (mounted) {
      if (Navigator.canPop(context)) {
        Navigator.pop(context);
      }
    }
  }

  /// Show snooze options dialog
  void _showSnoozeDialog() {
    if (VoiceCustomizationService().current.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    final presets = VoiceCustomizationService().current.snoozePresets;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade900,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey.shade600,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Text(
              trOrFallback('call.snooze', 'Ertele'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: presets.map(_buildSnoozeOption).toList(),
            ),
            const SizedBox(height: 20),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                trOrFallback('call.cancel', 'İptal'),
                style: TextStyle(color: Colors.grey.shade400, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSnoozeOption(int minutes) {
    return GestureDetector(
      onTap: () async {
        Navigator.pop(context);
        await _snoozeAlarm(minutes);
      },
      child: Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          color: Colors.pinkAccent.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.pinkAccent.withValues(alpha: 0.5)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$minutes',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              trOrFallback('call.minutes', 'dakika'),
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _snoozeAlarm(int minutes) async {
    _cancelPlayback();
    setState(() {
      _isReadingText =
          _isPlayingVoiceNote = _voicePaused = _isPlayingAudioFile = false;
    });
    final noteCubit = context.read<NoteCubit>();
    await _ttsService.stop();
    await _audioService.stop();
    unawaited(
        CallNotificationService.cleanupLegacyForAlarm(widget.alarmSettings.id));
    final snoozeSettings = await noteCubit.snoozeAlarm(
      widget.note,
      widget.alarmSettings,
      minutes,
    );
    if (snoozeSettings == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trOrFallback(
                'call.snoozeError',
                'Erteleme kurulamadı. Tekrar deneyin.',
              ),
            ),
          ),
        );
      }
      return;
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$minutes ${trOrFallback("call.minutes", "dakika")} (${snoozeSettings.dateTime})',
            style: const TextStyle(color: Colors.white),
          ),
          backgroundColor: Colors.black87,
          duration: const Duration(seconds: 3),
        ),
      );
      Navigator.pop(context);
    }
  }

  void _replayNote() async {
    _cancelPlayback();
    final id = _playbackId;
    await _ttsService.stop();
    await _audioService.stop();
    if (!_active(id)) return;
    setState(() {
      _isTtsPaused =
          _voicePaused = _isPlayingVoiceNote = _isPlayingAudioFile = false;
    });
    await _startNotePlayback();
  }

  void _toggleTtsPause() async {
    if (_isTtsPaused) {
      setState(() {
        _isTtsPaused = false;
        _isReadingText = true;
      });
      final resumedInPlace = await _ttsService.resume();
      if (!resumedInPlace) {
        await _startNotePlayback();
      }
    } else {
      _cancelPlayback();
      await _ttsService.pause();
      if (!mounted) return;
      setState(() {
        _isTtsPaused = true;
        _isReadingText = false;
      });
    }
  }

  void _openLink(String url) async {
    final uri = normalizeNoteWebLink(url);
    if (uri == null) {
      _showLinkError('note.invalidLink', 'Geçersiz bağlantı');
      return;
    }
    final host = uri.host;
    if (host == 'youtube.com' ||
        host.endsWith('.youtube.com') ||
        host == 'youtu.be' ||
        host.endsWith('.youtu.be')) {
      _showYoutubePlayer(uri.toString());
      return;
    }
    final opened = await openNoteWebLink(url);
    if (!opened && mounted) {
      _showLinkError('call.linkOpenError', 'Link açılamadı');
    }
  }

  void _showLinkError(String key, String fallback) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(trOrFallback(key, fallback))),
    );
  }

  void _showYoutubePlayer(String url) {
    final videoId = YoutubePlayer.convertUrlToId(url);
    if (videoId == null) {
      _showLinkError('call.invalidYoutubeLink', 'Geçersiz YouTube linki');
      return;
    }

    _youtubeController?.dispose();
    _youtubeController = YoutubePlayerController(
      initialVideoId: videoId,
      flags: const YoutubePlayerFlags(
        autoPlay: true,
        mute: false,
      ),
    );

    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () {
                    _youtubeController?.pause();
                    Navigator.pop(context);
                  },
                ),
              ],
            ),
            YoutubePlayer(
              controller: _youtubeController!,
              showVideoProgressIndicator: true,
              progressIndicatorColor: Colors.pinkAccent,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCallerImage() {
    final imagePath = widget.note.callerDisplayImagePathForLanguage(
      Localizations.localeOf(context).languageCode,
    );
    final isAsset = imagePath?.startsWith('assets/') ?? true;
    final portraitDecodeSize =
        (100 * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(240, 1024);

    return Container(
      width: 100,
      height: 100,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border:
            Border.all(color: Colors.white.withValues(alpha: 0.3), width: 2),
      ),
      child: ClipOval(
        child: imagePath != null
            ? (isAsset
                ? Image.asset(
                    imagePath,
                    fit: BoxFit.cover,
                    cacheWidth: portraitDecodeSize,
                  )
                : Image.file(
                    File(imagePath),
                    fit: BoxFit.cover,
                    cacheWidth: portraitDecodeSize,
                  ))
            : Image.asset(
                'assets/images/manager.webp',
                fit: BoxFit.cover,
                cacheWidth: portraitDecodeSize,
              ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    Color backgroundColor = Colors.white24,
    Color iconColor = Colors.white,
    bool isActive = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive ? Colors.white : backgroundColor,
            ),
            child: Icon(
              icon,
              color: isActive ? Colors.black : iconColor,
              size: 28,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  void _openMediaViewer(String type) {
    _mediaPageController?.dispose();
    _mediaPageController = null;
    setState(() {
      _mediaViewerType = type;
      _currentMediaIndex = 0;
      _showMediaViewer = true;
    });
  }

  void _closeMediaViewer() {
    _videoController?.pause();
    _videoController?.dispose();
    _videoController = null;
    _currentVideoPath = null;
    _isVideoInitialized = false;
    _isVideoPlaying = false;
    _mediaPageController?.dispose();
    _mediaPageController = null;
    if (mounted) {
      setState(() => _showMediaViewer = false);
    }
  }

  Widget _buildMediaViewer() {
    List<Map<String, String>> allMedia = [];

    if (_mediaViewerType == 'images' || _mediaViewerType == 'all') {
      allMedia.addAll(
          widget.note.imagePaths?.map((p) => {'type': 'image', 'path': p}) ??
              []);
    }
    if (_mediaViewerType == 'videos' || _mediaViewerType == 'all') {
      allMedia.addAll(
          widget.note.videoPaths?.map((p) => {'type': 'video', 'path': p}) ??
              []);
    }

    if (allMedia.isEmpty) return const SizedBox();

    _mediaPageController ??= PageController(initialPage: _currentMediaIndex);

    void goToPrevious() {
      if (_currentMediaIndex > 0) {
        _mediaPageController!.previousPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    }

    void goToNext() {
      if (_currentMediaIndex < allMedia.length - 1) {
        _mediaPageController!.nextPage(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    }

    return Container(
      color: Colors.black.withValues(alpha: 0.9),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: Text(
                  '${_currentMediaIndex + 1} / ${allMedia.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  PageView.builder(
                    controller: _mediaPageController,
                    itemCount: allMedia.length,
                    onPageChanged: (index) {
                      setState(() => _currentMediaIndex = index);
                    },
                    itemBuilder: (context, index) {
                      final media = allMedia[index];
                      if (media['type'] == 'image') {
                        return InteractiveViewer(
                          child: Image.file(
                            File(media['path']!),
                            fit: BoxFit.contain,
                            cacheWidth: 1440,
                          ),
                        );
                      } else {
                        return _buildVideoPlayer(media['path']!);
                      }
                    },
                  ),
                  if (_currentMediaIndex > 0)
                    Positioned(
                      left: 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: GestureDetector(
                          onTap: goToPrevious,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_back_ios,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (_currentMediaIndex < allMedia.length - 1)
                    Positioned(
                      right: 8,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: GestureDetector(
                          onTap: goToNext,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.5),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.arrow_forward_ios,
                              color: Colors.white,
                              size: 24,
                            ),
                          ),
                        ),
                      ),
                    ),
                  Positioned(
                    right: 20,
                    bottom: 30,
                    child: GestureDetector(
                      onTap: _closeMediaViewer,
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.red.shade600,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.red.withValues(alpha: 0.5),
                              blurRadius: 15,
                              spreadRadius: 3,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVideoPlayer(String videoPath) {
    if (_currentVideoPath != videoPath) {
      _currentVideoPath = videoPath;
      _youtubeController?.pause();

      _videoController?.dispose();
      final controller = VideoPlayerController.file(File(videoPath));
      _videoController = controller;
      controller.initialize().then((_) {
        if (mounted && _videoController == controller) {
          setState(() {
            _isVideoInitialized = true;
          });
        }
      }).catchError((e) {
        if (mounted && _videoController == controller) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '${trOrFallback("call.videoLoadError", "Video yüklenemedi")}: $e',
              ),
            ),
          );
        }
      });
      _isVideoInitialized = false;
      _isVideoPlaying = false;
    }

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (!_isVideoInitialized)
            Column(
              children: [
                const CircularProgressIndicator(color: Colors.white),
                const SizedBox(height: 16),
                Text(
                  trOrFallback('call.videoLoading', 'Video yükleniyor...'),
                  style: const TextStyle(color: Colors.white),
                ),
              ],
            )
          else
            GestureDetector(
              onTap: () {
                setState(() {
                  if (_videoController!.value.isPlaying) {
                    _videoController!.pause();
                    _isVideoPlaying = false;
                  } else {
                    _videoController!.play();
                    _isVideoPlaying = true;
                  }
                });
              },
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(
                    aspectRatio: _videoController!.value.aspectRatio > 0
                        ? _videoController!.value.aspectRatio
                        : 16 / 9,
                    child: VideoPlayer(_videoController!),
                  ),
                  if (!_isVideoPlaying)
                    Container(
                      width: 80,
                      height: 80,
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow,
                        color: Colors.white,
                        size: 50,
                      ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text(
            videoPath.split('/').last,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  /// Build media access buttons for quick access to images, videos, links
  Widget _buildMediaAccessButtons() {
    final hasImages = widget.note.imagePaths?.isNotEmpty ?? false;
    final hasVideos = widget.note.videoPaths?.isNotEmpty ?? false;
    final hasLinks = widget.note.links?.isNotEmpty ?? false;

    if (!hasImages && !hasVideos && !hasLinks) {
      return const SizedBox();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (hasImages)
              _buildMediaAccessButton(
                icon: Icons.photo,
                label:
                    '${trOrFallback("call.images", "Resimler")} (${widget.note.imagePaths!.length})',
                onTap: () => _openMediaViewer('images'),
                color: Colors.pinkAccent,
              ),
            if (hasImages && (hasVideos || hasLinks)) const SizedBox(width: 8),
            if (hasVideos)
              _buildMediaAccessButton(
                icon: Icons.videocam,
                label:
                    '${trOrFallback("call.videos", "Videolar")} (${widget.note.videoPaths!.length})',
                onTap: () => _openMediaViewer('videos'),
                color: Colors.purpleAccent,
              ),
            if (hasVideos && hasLinks) const SizedBox(width: 8),
            if (hasLinks)
              _buildMediaAccessButton(
                icon: Icons.link,
                label:
                    '${trOrFallback("call.links", "Linkler")} (${widget.note.links!.length})',
                onTap: _showLinksBottomSheet,
                color: Colors.blueAccent,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMediaAccessButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required Color color,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 18),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLinksBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: Colors.grey.shade900,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: Colors.grey.shade600,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Text(
              trOrFallback('call.webLinks', 'Web Bağlantıları'),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            ...?widget.note.links?.map((link) => GestureDetector(
                  onTap: () {
                    Navigator.pop(context);
                    _openLink(link);
                  },
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border:
                          Border.all(color: Colors.blue.withValues(alpha: 0.3)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.open_in_new,
                            color: Colors.blue, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            link,
                            style: const TextStyle(
                              color: Colors.blue,
                              fontSize: 14,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
                          ),
                        ),
                      ],
                    ),
                  ),
                )),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(
                trOrFallback('call.close', 'Kapat'),
                style: TextStyle(color: Colors.grey.shade400, fontSize: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Build voice note playback controls
  Widget _buildVoiceNoteControls() {
    final voicePaths = widget.note.allVoiceNotePaths;
    final hasVoiceNote = voicePaths.isNotEmpty;
    final hasAudioFile = widget.note.audioFilePath != null;

    if (!hasVoiceNote && !hasAudioFile) {
      return const SizedBox();
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: [
          if (hasVoiceNote)
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                  border:
                      Border.all(color: Colors.green.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () async {
                        if (_isPlayingVoiceNote) {
                          await _audioService.pause();
                          if (mounted) {
                            setState(() {
                              _voicePaused = true;
                              _isPlayingVoiceNote = false;
                            });
                          }
                        } else if (_voicePaused) {
                          await _audioService.resume();
                          if (mounted) {
                            setState(() {
                              _voicePaused = false;
                              _isPlayingVoiceNote = true;
                            });
                          }
                        } else {
                          _cancelPlayback();
                          final id = _playbackId;
                          setState(() => _isReadingText = _isTtsPaused = false);
                          await _ttsService.stop();
                          if (_active(id)) await _playRecordings(id);
                        }
                      },
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.green,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.green.withValues(alpha: 0.4),
                              blurRadius: 10,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Icon(
                          _isPlayingVoiceNote ? Icons.pause : Icons.play_arrow,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                    if (_isPlayingVoiceNote || _voicePaused) ...[
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () async {
                          _cancelPlayback();
                          await _audioService.stop();
                          if (mounted) {
                            setState(() {
                              _voicePaused = false;
                              _isPlayingVoiceNote = false;
                            });
                          }
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.red.shade600,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.red.withValues(alpha: 0.4),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.stop,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            trOrFallback(
                              'call.voiceNoteRecording',
                              'Sesli Not Kaydı',
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            _isPlayingVoiceNote
                                ? trOrFallback('call.playing', 'Çalıyor...')
                                : trOrFallback('call.play', 'Oynat'),
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (hasVoiceNote && hasAudioFile) const SizedBox(width: 8),
          if (hasAudioFile)
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.pinkAccent.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                      color: Colors.pinkAccent.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () async {
                        _cancelPlayback();
                        final id = _playbackId;
                        await _ttsService.stop();
                        if (!_active(id)) return;
                        _isReadingText = _isTtsPaused = false;
                        _voicePaused = false;
                        _isPlayingVoiceNote = false;
                        if (_isPlayingAudioFile) {
                          await _audioService.pause();
                          setState(() => _isPlayingAudioFile = false);
                        } else {
                          await _audioService.play(widget.note.audioFilePath!);
                          setState(() => _isPlayingAudioFile = true);
                        }
                      },
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.pinkAccent,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.pinkAccent.withValues(alpha: 0.4),
                              blurRadius: 10,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Icon(
                          _isPlayingAudioFile ? Icons.pause : Icons.play_arrow,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                    if (_isPlayingAudioFile) ...[
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () async {
                          await _audioService.stop();
                          setState(() => _isPlayingAudioFile = false);
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.red.shade600,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.red.withValues(alpha: 0.4),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.stop,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            trOrFallback(
                              'call.voiceNoteAttachment',
                              'Sesli Not Eki',
                            ),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            _isPlayingAudioFile
                                ? trOrFallback('call.playing', 'Çalıyor...')
                                : widget.note.audioFilePath!.split('/').last,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.7),
                              fontSize: 10,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    _cancelPlayback();
    _audioService.setCompletionHandler(null);
    _ttsService.stop();
    _audioService.stop();
    _mediaPageController?.dispose();
    _videoController?.dispose();
    _youtubeController?.dispose();
    _bounceController.dispose();
    _glowController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_showMediaViewer) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) async {
          if (didPop) return;
          _closeMediaViewer();
        },
        child: Scaffold(body: _buildMediaViewer()),
      );
    }

    final imagePath = widget.note.callerDisplayImagePathForLanguage(
      Localizations.localeOf(context).languageCode,
    );
    final isAsset = imagePath?.startsWith('assets/') ?? true;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        if (!VoiceCustomizationService().current.confirmExitCall) {
          await _endCall();
          return;
        }
        final shouldExit = await CallExitDialog.show(context);
        if (shouldExit == true) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (imagePath != null)
              isAsset
                  ? Image.asset(imagePath, fit: BoxFit.cover, cacheWidth: 720)
                  : Image.file(
                      File(imagePath),
                      fit: BoxFit.cover,
                      cacheWidth: 240,
                    )
            else
              Image.asset(
                'assets/images/manager.webp',
                fit: BoxFit.cover,
                cacheWidth: 720,
              ),
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.5),
                      Colors.black.withValues(alpha: 0.8),
                    ],
                  ),
                ),
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 680;
                  return Column(
                    children: [
                      SizedBox(height: compact ? 12 : 40),
                      _buildCallerImage(),
                      SizedBox(height: compact ? 8 : 16),
                      Text(
                        widget.note.contactName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _formatDuration(_callDuration),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_isReadingText || _isPlayingVoiceNote)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.3),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Colors.green,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _isReadingText
                                    ? trOrFallback(
                                        'call.readingNote',
                                        'Notu okuyor...',
                                      )
                                    : trOrFallback(
                                        'call.playingVoiceRecording',
                                        'Sesli not kaydı çalıyor...',
                                      ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Spacer(),
                      if (_liveTextContent.trim().isNotEmpty)
                        Flexible(
                          flex: 3,
                          child: ValueListenableBuilder<
                              UserCustomizationPreferences>(
                            valueListenable:
                                VoiceCustomizationService().notifier,
                            builder: (context, prefs, _) {
                              final hasCustomColor = widget.note.colorPalette !=
                                      null &&
                                  widget.note.colorPalette!.trim().isNotEmpty;
                              final palette = hasCustomColor
                                  ? NoteTextColorPalette.fromStorage(
                                      widget.note.colorPalette,
                                    )
                                  : prefs.noteTextColorPalette;
                              return Container(
                                margin:
                                    const EdgeInsets.symmetric(horizontal: 18),
                                padding: EdgeInsets.all(compact ? 12 : 16),
                                constraints: BoxConstraints(
                                  minHeight: compact ? 76 : 96,
                                  maxHeight:
                                      MediaQuery.of(context).size.height *
                                          (compact ? 0.24 : 0.30),
                                ),
                                decoration: BoxDecoration(
                                  color: palette.darkBg.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: palette.darkBorder
                                        .withValues(alpha: 0.8),
                                    width: 1.2,
                                  ),
                                ),
                                child: Scrollbar(
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    child: InteractiveNoteContent(
                                      content: _liveTextContent,
                                      isDarkSurface: true,
                                      initiallyExpanded: true,
                                      showContainer: false,
                                      // Keep checklist rendering/toggling, but do
                                      // not expose the inline "+ Görev" composer
                                      // on the answered-call reading surface.
                                      showActionBar: false,
                                      colorPalette: palette,
                                      fontSize: compact ? 14 : 15,
                                      onContentChanged: (updated) {
                                        setState(
                                          () => _liveTextContent = updated,
                                        );
                                        try {
                                          context
                                              .read<NoteCubit>()
                                              .updateNoteTextContent(
                                                widget.note.id,
                                                updated,
                                              );
                                        } catch (_) {
                                          // Isolated widget tests may omit NoteCubit.
                                        }
                                      },
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      SizedBox(height: compact ? 4 : 8),
                      _buildMediaAccessButtons(),
                      SizedBox(height: compact ? 4 : 8),
                      _buildVoiceNoteControls(),
                      const Spacer(),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 30),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildActionButton(
                              icon: Icons.replay,
                              label: trOrFallback('call.repeat', 'Tekrar'),
                              onTap: _replayNote,
                            ),
                            const SizedBox(width: 40),
                            _buildActionButton(
                              icon:
                                  _isTtsPaused ? Icons.play_arrow : Icons.pause,
                              label: _isTtsPaused
                                  ? trOrFallback('call.resume', 'Devam Et')
                                  : trOrFallback('call.pause', 'Duraklat'),
                              onTap: _toggleTtsPause,
                              isActive: !_isTtsPaused,
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: compact ? 8 : 15),
                      GestureDetector(
                        onVerticalDragEnd: (details) {
                          if (details.velocity.pixelsPerSecond.dy < -100) {
                            _showSnoozeDialog();
                          } else if (details.velocity.pixelsPerSecond.dy >
                              100) {
                            _endCall();
                          }
                        },
                        child: Column(
                          children: [
                            GestureDetector(
                              onTap: _showSnoozeDialog,
                              behavior: HitTestBehavior.opaque,
                              child: AnimatedBuilder(
                                animation: _bounceAnimation,
                                builder: (context, child) {
                                  return Transform.translate(
                                    offset:
                                        Offset(0, -_bounceAnimation.value * 8),
                                    child: Column(
                                      children: [
                                        Text(
                                          trOrFallback('call.snooze', 'Ertele'),
                                          style: TextStyle(
                                            color: Colors.white.withValues(
                                                alpha: 0.5 +
                                                    (_bounceAnimation.value *
                                                        0.3)),
                                            fontSize: 11,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                        Icon(
                                          Icons.keyboard_double_arrow_up,
                                          color: Colors.white.withValues(
                                              alpha: 0.5 +
                                                  (_bounceAnimation.value *
                                                      0.3)),
                                          size: 28,
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: _endCall,
                              child: AnimatedBuilder(
                                animation: _glowAnimation,
                                builder: (context, child) {
                                  return Container(
                                    width: 75,
                                    height: 75,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: Colors.red,
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.red.withValues(
                                              alpha: _glowAnimation.value),
                                          blurRadius:
                                              25 + (_glowAnimation.value * 15),
                                          spreadRadius:
                                              5 + (_glowAnimation.value * 5),
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.call_end,
                                      color: Colors.white,
                                      size: 38,
                                    ),
                                  );
                                },
                              ),
                            ),
                            const SizedBox(height: 8),
                            AnimatedBuilder(
                              animation: _bounceAnimation,
                              builder: (context, child) {
                                return Transform.translate(
                                  offset: Offset(0, _bounceAnimation.value * 8),
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.keyboard_double_arrow_down,
                                        color: Colors.white.withValues(
                                            alpha: 0.5 +
                                                (_bounceAnimation.value * 0.3)),
                                      ),
                                      Text(
                                        trOrFallback('call.finish', 'Bitir'),
                                        style: TextStyle(
                                          color: Colors.white.withValues(
                                              alpha: 0.5 +
                                                  (_bounceAnimation.value *
                                                      0.3)),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: compact ? 8 : 20),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
