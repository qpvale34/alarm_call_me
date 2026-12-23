import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:alarm/alarm.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/services/call_occurrence_repository.dart';
import 'package:clock_analog/services/call_notification_service.dart';
import 'package:clock_analog/services/note_alarm_service.dart';
import 'package:clock_analog/services/tts_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/call_view/active_call_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:clock_analog/core/performance_trace.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:clock_analog/services/sound_settings_service.dart';
import 'package:clock_analog/services/call_silence_key_service.dart';

/// Premium incoming call screen with realistic animations
class IncomingCallScreen extends StatefulWidget {
  final NoteModel note;
  final AlarmSettings alarmSettings;
  final ValueChanged<PerformanceSpan>? onAnswer;

  const IncomingCallScreen({
    super.key,
    required this.note,
    required this.alarmSettings,
    this.onAnswer,
  });

  @override
  State<IncomingCallScreen> createState() => _IncomingCallScreenState();
}

class _IncomingCallScreenState extends State<IncomingCallScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  late AnimationController _ringController;
  late AnimationController _buttonScaleController;
  late Animation<double> _pulseAnimation;
  late Animation<double> _ringAnimation;

  // Focus node for hardware key detection
  final FocusNode _focusNode = FocusNode();

  final CallSilenceKeyService _silenceKeys = CallSilenceKeyService();
  bool _muted = false;
  bool _navigationActionInFlight = false;
  bool _muteInFlight = false;

  @override
  void initState() {
    super.initState();
    _initAnimations();
    _setFullScreen();

    // Request focus to capture key events
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.note.hasTextToRead &&
          VoiceCustomizationService().current.autoStartReadingOnAnswer) {
        unawaited(TtsService()
            .prepareCall(
                text: widget.note.textContent,
                noteVoice: widget.note.readerVoice,
                localeCode: EasyLocalization.of(context)?.locale.languageCode)
            .catchError((Object error, StackTrace stack) {
          AppLogger.error('Call TTS preparation failed', error, stack);
        }));
      }
      unawaited(
        CallNotificationService.markCallUiVisible(
          note: widget.note,
          alarmId: widget.alarmSettings.id,
          snoozed: NoteAlarmService.isSnoozeAlarm(widget.alarmSettings),
        ),
      );
      _focusNode.requestFocus();
    });

    unawaited(_silenceKeys.start(_muteAlarm));
  }

  void _initAnimations() {
    // Pulse animation for caller image
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.08).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Ring animation for outer circles
    _ringController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _ringAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _ringController, curve: Curves.easeOut),
    );

    // Button scale animation (used for tap feedback)
    _buttonScaleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    );
  }

  void _setFullScreen() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _pulseController.dispose();
    _ringController.dispose();
    _buttonScaleController.dispose();

    unawaited(_silenceKeys.stop());

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  // Stop this occurrence through the serialized per-note alarm queue.
  Future<void> _muteAlarm() async {
    if (_muteInFlight || _muted || _navigationActionInFlight) return;
    _muteInFlight = true;
    if (VoiceCustomizationService().current.hapticsEnabled) {
      HapticFeedback.lightImpact();
    }
    try {
      unawaited(CallNotificationService.cleanupLegacyForAlarm(
          widget.alarmSettings.id));
      await context
          .read<NoteCubit>()
          .stopAlarmForUserAction(widget.note, widget.alarmSettings.id);
      _muted = true;
      unawaited(_silenceKeys.stop());
    } catch (error, stack) {
      AppLogger.error('Unable to silence incoming call', error, stack);
    } finally {
      _muteInFlight = false;
    }
  }

  void _answerCall() {
    if (_navigationActionInFlight) return;
    _navigationActionInFlight = true;
    unawaited(_silenceKeys.stop());
    final span = PerformanceTrace.start(
      'answer_tap_to_active_frame',
      arguments: {'alarm_id': widget.alarmSettings.id},
    );
    if (VoiceCustomizationService().current.hapticsEnabled) {
      HapticFeedback.heavyImpact();
    }
    final onAnswer = widget.onAnswer;
    if (onAnswer != null) {
      onAnswer(span);
      return;
    }
    if (!mounted) {
      span.end(arguments: {'result': 'unmounted'});
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        settings: const RouteSettings(name: 'ActiveCallScreen'),
        builder: (context) => ActiveCallScreen(
          note: widget.note,
          alarmSettings: widget.alarmSettings,
        ),
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => span.end(arguments: {'result': 'shown'}),
    );
  }

  void _declineCall() async {
    if (_navigationActionInFlight) return;
    _navigationActionInFlight = true;
    unawaited(_silenceKeys.stop());
    HapticFeedback.heavyImpact();
    await CallOccurrenceRepository().mark(
      widget.note,
      widget.alarmSettings,
      CallOccurrenceDisposition.declined,
    );
    if (!mounted) return;

    unawaited(
      Future.wait([
        CallNotificationService.cleanupLegacyForAlarm(widget.alarmSettings.id),
        context
            .read<NoteCubit>()
            .stopAlarmForUserAction(widget.note, widget.alarmSettings.id),
      ]).then<void>((_) {}),
    );

    if (mounted) {
      Navigator.pop(context);
    }
  }

  Widget _buildCallerImage() {
    final imagePath = widget.note.callerDisplayImagePath;
    final isAsset = imagePath?.startsWith('assets/') ?? true;
    final portraitDecodeSize =
        (250 * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(500, 2048);

    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: _pulseAnimation.value,
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  color: Colors.white.withValues(alpha: 0.3), width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.3),
                  blurRadius: 30,
                  spreadRadius: 5,
                ),
              ],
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
          ),
        );
      },
    );
  }

  Widget _buildRippleEffects() {
    return AnimatedBuilder(
      animation: _ringAnimation,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: List.generate(3, (index) {
            final delay = index * 0.3;
            final animValue = ((_ringAnimation.value + delay) % 1.0);
            return Opacity(
              opacity: (1 - animValue) * 0.4,
              child: Container(
                width: 250 + (animValue * 180),
                height: 250 + (animValue * 180),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white,
                    width: 2 * (1 - animValue),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }

  Widget _buildAnswerButton() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: 0.95 + (_pulseAnimation.value - 1.0) * 1.5,
          child: GestureDetector(
            onTap: _answerCall,
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.green,
                boxShadow: [
                  BoxShadow(
                    color: Colors.green.withValues(
                        alpha: 0.3 + (_pulseAnimation.value - 1.0) * 3),
                    blurRadius: 20 + (_pulseAnimation.value - 1.0) * 100,
                    spreadRadius: 5 + (_pulseAnimation.value - 1.0) * 50,
                  ),
                ],
              ),
              child: const Icon(
                Icons.call,
                color: Colors.white,
                size: 35,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDeclineButton() {
    return AnimatedBuilder(
      animation: _pulseAnimation,
      builder: (context, child) {
        return Transform.scale(
          scale: 0.95 + (_pulseAnimation.value - 1.0) * 1.2,
          child: GestureDetector(
            onTap: _declineCall,
            child: Container(
              width: 70,
              height: 70,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.red,
                boxShadow: [
                  BoxShadow(
                    color: Colors.red.withValues(
                        alpha: 0.3 + (_pulseAnimation.value - 1.0) * 2.5),
                    blurRadius: 20 + (_pulseAnimation.value - 1.0) * 80,
                    spreadRadius: 5 + (_pulseAnimation.value - 1.0) * 40,
                  ),
                ],
              ),
              child: const Icon(
                Icons.call_end,
                color: Colors.white,
                size: 35,
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final imagePath = widget.note.callerDisplayImagePath;
    final isAsset = imagePath?.startsWith('assets/') ?? true;

    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (KeyEvent event) {
        if (event is! KeyDownEvent) return;
        final key = switch (event.logicalKey) {
          LogicalKeyboardKey.audioVolumeUp => 'volumeUp',
          LogicalKeyboardKey.audioVolumeDown => 'volumeDown',
          LogicalKeyboardKey.audioVolumeMute => 'volumeMute',
          _ => '',
        };
        if (SoundSettingsService().current.silencesKey(key)) {
          unawaited(_muteAlarm());
        }
      },
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Background image with blur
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

            // Blur and dark overlay
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 25, sigmaY: 25),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.4),
                      Colors.black.withValues(alpha: 0.7),
                    ],
                  ),
                ),
              ),
            ),

            // Content
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 680;
                  return Column(
                    children: [
                      SizedBox(height: compact ? 16 : 60),

                      // "Incoming Call" text
                      Text(
                        'call.incoming'.tr(),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 16,
                          letterSpacing: 2,
                        ),
                      ),

                      const SizedBox(height: 8),

                      // Caller name
                      Text(
                        widget.note.contactName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1,
                        ),
                      ),

                      const SizedBox(height: 8),

                      const Spacer(),

                      // Caller image with ripple effects
                      Flexible(
                        flex: 6,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SizedBox(
                            width: 430,
                            height: 430,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                _buildRippleEffects(),
                                _buildCallerImage(),
                              ],
                            ),
                          ),
                        ),
                      ),

                      const Spacer(),

                      // Answer and Decline buttons
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 60),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              children: [
                                _buildDeclineButton(),
                                const SizedBox(height: 12),
                                Text(
                                  'call.decline'.tr(),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              children: [
                                _buildAnswerButton(),
                                const SizedBox(height: 12),
                                Text(
                                  'call.answer'.tr(),
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      SizedBox(height: compact ? 16 : 50),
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
