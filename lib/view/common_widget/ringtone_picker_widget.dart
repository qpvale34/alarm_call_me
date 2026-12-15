import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:easy_localization/easy_localization.dart'; // Added
import 'package:audioplayers/audioplayers.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:flutter/foundation.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';

import 'attachment_source_sheet.dart';

enum _RingtoneSource { defaultTone, file, preview }

/// Built-in ringtone templates
class RingtoneTemplate {
  final String id;
  final String name;
  final String assetPath;
  final IconData icon;

  const RingtoneTemplate({
    required this.id,
    required this.name,
    required this.assetPath,
    required this.icon,
  });
}

/// Available ringtone templates
class RingtoneTemplates {
  static const defaultRingtone = RingtoneTemplate(
    id: 'default',
    name: 'note.defaultRingtone', // Use translation key
    assetPath: 'assets/audio/tune.mp3',
    icon: Icons.music_note,
  );

  static const all = [
    defaultRingtone,
    // Add more templates here if needed
  ];

  static RingtoneTemplate? getById(String id) {
    try {
      return all.firstWhere((r) => r.id == id);
    } catch (e) {
      return null;
    }
  }

  static RingtoneTemplate? getByPath(String? path) {
    if (path == null) return defaultRingtone;
    try {
      return all.firstWhere((r) => r.assetPath == path);
    } catch (e) {
      return null; // Return null if not found (custom path)
    }
  }
}

/// Neumorphic ringtone picker widget with 3D effects and File Picker support
class RingtonePickerWidget extends StatefulWidget {
  final String? selectedRingtonePath;
  final ValueChanged<String?> onRingtoneSelected;
  final bool compact;

  const RingtonePickerWidget({
    super.key,
    this.selectedRingtonePath,
    required this.onRingtoneSelected,
    this.compact = false,
  });

  @override
  State<RingtonePickerWidget> createState() => _RingtonePickerWidgetState();
}

class _RingtonePickerWidgetState extends State<RingtonePickerWidget> {
  AudioPlayer? _audioPlayer;
  String? _currentlyPlaying;
  StreamSubscription? _playerCompleteSubscription;
  Timer? _previewTimer;

  @override
  void dispose() {
    _playerCompleteSubscription?.cancel();
    _previewTimer?.cancel();
    _audioPlayer?.dispose();
    super.dispose();
  }

  Future<void> _playPreview(String path) async {
    try {
      final player = _audioPlayer ??= AudioPlayer();
      _previewTimer?.cancel();
      if (_currentlyPlaying != null) await player.stop();
      if (!mounted) return;
      if (_currentlyPlaying == path) {
        setState(() => _currentlyPlaying = null);
        return;
      }

      Source source;
      if (path.startsWith('assets/')) {
        source = AssetSource(path.replaceFirst('assets/', ''));
      } else {
        source = kIsWeb ? UrlSource(path) : DeviceFileSource(path);
      }

      await player.play(source);
      if (!mounted) return;
      setState(() => _currentlyPlaying = path);

      // Stop after 5 seconds preview
      _previewTimer = Timer(const Duration(seconds: 5), () {
        if (_currentlyPlaying == path && mounted) {
          player.stop();
          setState(() => _currentlyPlaying = null);
        }
      });

      // Listen for completion
      _playerCompleteSubscription?.cancel();
      _playerCompleteSubscription = player.onPlayerComplete.listen((_) {
        if (mounted && _currentlyPlaying == path) {
          setState(() => _currentlyPlaying = null);
        }
      });
    } catch (e) {
      AppLogger.log('Error playing audio: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${'note.errorPlay'.tr()} $e')),
        );
      }
    }
  }

  Future<void> _pickCustomRingtone() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.audio,
      );

      if (file != null && mounted) {
        final path = file.path ?? file.xFile.path;
        if (path.isEmpty) return;
        widget.onRingtoneSelected(path);
        _playPreview(path);
      }
    } catch (e) {
      AppLogger.log('Error picking file: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${'note.errorPick'.tr()} $e')),
        );
      }
    }
  }

  Future<void> _showRingtoneSources() async {
    final selectedPath = widget.selectedRingtonePath ??
        RingtoneTemplates.defaultRingtone.assetPath;
    final playing = _currentlyPlaying == selectedPath;
    final source = await showAttachmentSourceSheet<_RingtoneSource>(
      context,
      title: 'note.ringtone'.tr(),
      options: [
        (
          value: _RingtoneSource.defaultTone,
          icon: Icons.notifications_active_outlined,
          label: 'note.defaultRingtone'.tr(),
        ),
        (
          value: _RingtoneSource.file,
          icon: Icons.audio_file,
          label: 'note.pickRingtone'.tr(),
        ),
      ],
      extraAction: Builder(
        builder: (sheetContext) => TextButton.icon(
          onPressed: () => Navigator.pop(sheetContext, _RingtoneSource.preview),
          style: TextButton.styleFrom(foregroundColor: Colors.pinkAccent),
          icon: Icon(playing ? Icons.stop : Icons.play_arrow),
          label: Text(
            (playing ? 'note.stopRingtonePreview' : 'note.previewRingtone')
                .tr(),
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (source) {
      case _RingtoneSource.defaultTone:
        final path = RingtoneTemplates.defaultRingtone.assetPath;
        widget.onRingtoneSelected(path);
        await _playPreview(path);
      case _RingtoneSource.file:
        await _pickCustomRingtone();
      case _RingtoneSource.preview:
        await _playPreview(selectedPath);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final selectedTemplate =
        RingtoneTemplates.getByPath(widget.selectedRingtonePath);
    if (widget.compact) {
      return NeumorphicToolButton(
        key: const Key('editor-ringtone'),
        icon: Icons.music_note_rounded,
        label: 'note.ringtone'.tr(),
        detail: selectedTemplate?.name.tr() ?? 'note.customFileSelected'.tr(),
        selected: selectedTemplate == null || _currentlyPlaying != null,
        onPressed: _showRingtoneSources,
      );
    }
    final isCustom =
        selectedTemplate == null && widget.selectedRingtonePath != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              'note.ringtone'.tr(),
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (isCustom)
              Text(
                'note.customFileSelected'.tr(),
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.pinkAccent.shade200,
                  fontStyle: FontStyle.italic,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),

        // Ringtone cards with neumorphic styling
        SizedBox(
          height: 110,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              // Custom Ringtone Button
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: GestureDetector(
                  onTap: _pickCustomRingtone,
                  child: Neumorphic(
                    style: NeumorphicStyle(
                      depth: isCustom ? -4 : 3,
                      intensity: 0.65,
                      color: isCustom
                          ? Colors.pinkAccent.withValues(alpha: 0.1)
                          : Theme.of(context).scaffoldBackgroundColor,
                      boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(12)),
                      border: isCustom
                          ? const NeumorphicBorder(
                              color: Colors.pinkAccent, width: 2)
                          : const NeumorphicBorder.none(),
                    ),
                    child: Container(
                      width: 90,
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          NeumorphicIconBadge(
                            icon: Icons.audio_file,
                            size: 30,
                            iconSize: 19,
                            iconColor: isCustom
                                ? Colors.pinkAccent
                                : Colors.grey.shade600,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isCustom
                                ? 'note.fileSelected'.tr()
                                : 'note.pickFrom'.tr(),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isCustom
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: isCustom
                                  ? Colors.pinkAccent
                                  : Colors.grey.shade700,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (isCustom) ...[
                            const SizedBox(height: 4),
                            GestureDetector(
                              onTap: () =>
                                  _playPreview(widget.selectedRingtonePath!),
                              child: NeumorphicIconButton(
                                icon: _currentlyPlaying ==
                                        widget.selectedRingtonePath
                                    ? Icons.stop_circle
                                    : Icons.play_circle_outline,
                                iconSize: 18,
                                size: 20,
                                padding: const EdgeInsets.all(4),
                                radius: 9,
                                iconColor: Colors.pinkAccent,
                              ),
                            ),
                          ]
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Template Ringtones
              ...RingtoneTemplates.all.map((template) {
                final isSelected =
                    widget.selectedRingtonePath == template.assetPath;
                final isPlaying = _currentlyPlaying == template.assetPath;

                return Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: GestureDetector(
                    onTap: () {
                      widget.onRingtoneSelected(template.assetPath);
                      _playPreview(template.assetPath);
                    },
                    child: Neumorphic(
                      style: NeumorphicStyle(
                        depth: isSelected ? -4 : 3,
                        intensity: 0.65,
                        color: isSelected
                            ? Colors.pinkAccent.withValues(alpha: 0.2)
                            : Theme.of(context).scaffoldBackgroundColor,
                        boxShape: NeumorphicBoxShape.roundRect(
                            BorderRadius.circular(12)),
                        border: isSelected
                            ? const NeumorphicBorder(
                                color: Colors.pinkAccent, width: 2)
                            : const NeumorphicBorder.none(),
                      ),
                      child: Container(
                        width: 90,
                        padding: const EdgeInsets.all(8),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                NeumorphicIconBadge(
                                  icon: template.icon,
                                  size: 30,
                                  iconSize: 19,
                                  iconColor: isSelected
                                      ? Colors.pinkAccent
                                      : Colors.grey.shade600,
                                ),
                                const SizedBox(width: 4),
                                GestureDetector(
                                  onTap: () => _playPreview(template.assetPath),
                                  child: NeumorphicIconButton(
                                    icon: isPlaying
                                        ? Icons.stop_circle
                                        : Icons.play_circle_outline,
                                    iconSize: 18,
                                    size: 20,
                                    padding: const EdgeInsets.all(4),
                                    radius: 9,
                                    iconColor: isSelected
                                        ? Colors.pinkAccent
                                        : Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              template.name.tr(), // Use translation key
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                                color: isSelected
                                    ? Colors.pinkAccent
                                    : Colors.grey.shade700,
                              ),
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (isSelected)
                              Padding(
                                padding: const EdgeInsets.only(top: 4.0),
                                child: const Icon(Icons.check_circle,
                                    size: 14, color: Colors.pinkAccent),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }
}
