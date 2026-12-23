import 'package:clock_analog/utils/note_schedule_edit_policy.dart';
import 'package:clock_analog/services/premium_service.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:clock_analog/utils/interactive_note_parser.dart';
import 'package:clock_analog/utils/localization_utils.dart';
import 'package:clock_analog/utils/note_web_link.dart';
import 'package:clock_analog/view/common_widget/note_emoji_picker.dart';
import 'package:clock_analog/utils/video_thumbnail_helper.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:clock_analog/model/note_model.dart';
import 'package:clock_analog/model/template_contact.dart';
import 'package:clock_analog/utils/repeat_utils.dart';
import 'package:clock_analog/view/note_view/note_delivery_switch.dart';
import 'package:clock_analog/services/quick_note_preferences.dart';
import 'package:clock_analog/services/trash_preferences.dart';
import 'package:clock_analog/view/note_view/note_editor_time_presets.dart';
import 'package:clock_analog/view/note_view/note_reader_voice_picker.dart';
import 'package:clock_analog/services/audio_record_service.dart';
import 'package:clock_analog/services/caller_avatar_service.dart';
import 'package:clock_analog/services/voice_customization_service.dart';
import 'package:clock_analog/view/common_widget/attachment_source_sheet.dart';
import 'package:clock_analog/view/common_widget/neumorphic_pickers.dart';
import 'package:clock_analog/view/common_widget/neumorphic_controls.dart';
import 'package:clock_analog/view/common_widget/note_content_info_banner.dart';
import 'package:clock_analog/view/common_widget/premium_feature_gate.dart';
import 'package:clock_analog/view/common_widget/ringtone_picker_widget.dart';
import 'package:clock_analog/view/note_view/widgets/caller_avatar_calibration_dialog.dart';
import 'package:clock_analog/view_model/bloc/note_bloc/note_cubit.dart';
import 'package:clock_analog/core/logger.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:image_picker/image_picker.dart';

enum _VoiceSource { recording, file }

// Re-enabled for DateFormat

/// Note editor screen for creating and editing notes
class NoteEditorView extends StatefulWidget {
  final NoteModel? existingNote;
  final String? initialAction;
  final PremiumService? premiumService;

  const NoteEditorView(
      {super.key, this.existingNote, this.initialAction, this.premiumService});

  @override
  State<NoteEditorView> createState() => _NoteEditorViewState();
}

class _NoteEditorViewState extends State<NoteEditorView> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _callerNameController =
      TextEditingController(); // Added caller name controller
  final _textContentController = TextEditingController();
  final _linkController = TextEditingController();
  final AudioRecordService _audioService = AudioRecordService();
  final CallerAvatarService _callerAvatarService = const CallerAvatarService();
  final ImagePicker _imagePicker = ImagePicker();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _linkFocusNode =
      FocusNode(); // Added focus node for link input
  final FocusNode _contentFocusNode =
      FocusNode(); // Added focus node for content input

  final GlobalKey _voiceSectionKey = GlobalKey();
  final GlobalKey _mediaSectionKey = GlobalKey();
  final GlobalKey _linksSectionKey = GlobalKey(); // Added key for links section

  TemplateContact? _selectedContact;
  String? _customImagePath;
  String? _voiceNotePath;
  List<String> _imagePaths = [];
  List<String> _videoPaths = [];
  List<String> _links = [];
  DateTime _alarmTime = DateTime.now();
  String? _ringtonePath;
  String _repeatType = 'none';
  List<int> _selectedWeekDays = []; // 0-6 for weekly repeat
  int? _selectedMonthlyDay;
  bool _isPinned = false;
  String? _readerVoiceName;
  String? _readerVoiceLocale;
  TimeOfDay? _morningTime;
  TimeOfDay? _eveningTime;
  bool? _morningPresetSelected;
  DateTime? _timeBeforePreset;
  NoteDeliveryMode _deliveryMode = NoteDeliveryMode.call;
  bool _isRecording = false;
  bool _isEditing = false;
  bool _isSaving = false;
  bool _isDeleting = false;
  String _initialCallerName = '';
  String?
      _audioFilePath; // For picked audio files (separate from voice recording)
  bool _isPlayingVoice = false; // Track voice note playback
  bool _isPlayingAudio = false; // Track audio file playback
  bool _isContentExpanded = false; // Expanded writing canvas height toggle
  String? _noteColorPalette; // Per-note color override (null = global default)
  String? _titleColorPalette;
  final Map<String, Future<Uint8List?>> _thumbnailFutures = {};
  Timer? _initialActionTimer;
  Timer? _initialActionFollowupTimer;

  @override
  void initState() {
    super.initState();
    _loadTimePresets();
    _audioService.setCompletionHandler(() {
      if (!mounted) return;
      setState(() {
        _isPlayingVoice = false;
        _isPlayingAudio = false;
      });
    });

    final userPrefs = VoiceCustomizationService().current;
    _selectedContact = TemplateContacts.getById(userPrefs.defaultContactId) ??
        TemplateContacts.defaultContact;
    _callerNameController.text = _selectedContact?.name.tr() ?? '';
    _initialCallerName = _callerNameController.text;
    if (widget.existingNote == null && userPrefs.defaultRingtonePath != null) {
      _ringtonePath = userPrefs.defaultRingtonePath;
    }

    // Auto-focus content field if new note and no specific action (like voice/camera)
    if (widget.existingNote == null &&
        widget.initialAction == null &&
        userPrefs.autoFocusContentOnNewNote) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _contentFocusNode.requestFocus();
      });
    }

    if (widget.existingNote != null) {
      _isEditing = true;
      _loadExistingNote();
    }

    // Widget'tan gelen aksiyonları işle (kamera veya ses kaydı)
    // Kısa gecikme ekliyoruz çünkü:
    //   1. Scroll'un çalışması için layout'un tamamen render olması gerekir
    //   2. Kamera/ses izin diyaloglarının hemen açılması kullanıcı deneyimini iyileştirir
    if (widget.initialAction != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Kısa bekleme: Sayfa animasyonu tamamlansın, scroll hazır olsun
        _initialActionTimer = Timer(const Duration(milliseconds: 400), () {
          if (!mounted) return;

          if (widget.initialAction == 'voice') {
            // Ses sekmesine scroll et ve kaydı başlat
            _scrollToSection(_voiceSectionKey);
            _initialActionFollowupTimer = Timer(
              const Duration(milliseconds: 200),
              () {
                if (mounted) _startRecording();
              },
            );
          } else if (widget.initialAction == 'camera') {
            // Medya sekmesine scroll et ve kamerayı aç
            _scrollToSection(_mediaSectionKey);
            _initialActionFollowupTimer = Timer(
              const Duration(milliseconds: 200),
              () {
                if (mounted) _pickImageFromSource(ImageSource.camera);
              },
            );
          } else if (widget.initialAction == 'link') {
            // Link sekmesine scroll et ve inputa odaklan
            _scrollToSection(_linksSectionKey);
            _initialActionFollowupTimer = Timer(
              const Duration(milliseconds: 200),
              () {
                if (mounted) {
                  FocusScope.of(context).requestFocus(_linkFocusNode);
                }
              },
            );
          }
        });
      });
    }
  }

  void _scrollToSection(GlobalKey key) {
    final context = key.currentContext;
    if (context != null) {
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 500),
        curve: Curves.easeInOut,
      );
    }
  }

  void _loadExistingNote() {
    if (widget.existingNote == null) return;
    final note = widget.existingNote!;
    _titleController.text = note.title;
    _textContentController.text = note.textContent ?? '';
    _voiceNotePath = note.voiceNotePath;
    _imagePaths = List<String>.from(note.imagePaths ?? const <String>[]);
    _videoPaths = List<String>.from(note.videoPaths ?? const <String>[]);
    _links = List<String>.from(note.links ?? const <String>[]);
    _alarmTime = note.alarmTime;
    _isPinned = note.isPinned;
    _readerVoiceName = note.readerVoiceName;
    _readerVoiceLocale = note.readerVoiceLocale;
    _deliveryMode = note.deliveryMode;
    _selectedMonthlyDay = note.monthlyDay;

    // Load contact
    if (note.contactId == TemplateContacts.customContactId) {
      _customImagePath = note.contactImagePath;
      _selectedContact = null;
    } else {
      _selectedContact = TemplateContacts.getById(note.contactId);
      _customImagePath = null;
    }
    _callerNameController.text = note.contactName; // Load caller name

    // Load ringtone
    _ringtonePath = note.ringtonePath;

    // Load audio file path (separate from voice note)
    _audioFilePath = note.audioFilePath;

    final repeatType = RepeatUtils.repeatType(note.repeatDays);
    _repeatType = repeatType;
    _selectedWeekDays = repeatType == 'weekly'
        ? (List<int>.from(note.repeatDays ?? const <int>[])..sort())
        : <int>[];
    _noteColorPalette = note.colorPalette;
    _titleColorPalette = note.titleColorPalette;
  }

  @override
  void dispose() {
    _initialActionTimer?.cancel();
    _initialActionFollowupTimer?.cancel();
    _audioService.setCompletionHandler(null);
    _audioService.stop();
    _audioService.cancelRecording();
    _thumbnailFutures.clear();
    _titleController.dispose();
    _callerNameController.dispose(); // Dispose caller name controller
    _textContentController.dispose();
    _linkController.dispose();
    _scrollController.dispose();
    _linkFocusNode.dispose();
    _contentFocusNode.dispose();
    super.dispose();
  }

  Future<void> _loadTimePresets() async {
    final times = await Future.wait([
      QuickNotePreferences.loadMorning(),
      QuickNotePreferences.loadEvening(),
    ]);
    if (mounted) {
      setState(() {
        _morningTime = times.first;
        _eveningTime = times.last;
      });
    }
  }

  void _toggleTimePreset(bool morning, bool enabled) {
    setState(() {
      if (!enabled) {
        if (_morningPresetSelected != morning) return;
        _alarmTime = _timeBeforePreset ?? _alarmTime;
        _timeBeforePreset = null;
        _morningPresetSelected = null;
        return;
      }
      _timeBeforePreset ??= _alarmTime;
      _morningPresetSelected = morning;
      final date = _timeBeforePreset!;
      final time = (morning ? _morningTime : _eveningTime)!;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final base = date.isBefore(today) ? today : date;
      final candidate =
          DateTime(base.year, base.month, base.day, time.hour, time.minute);
      _alarmTime = candidate.isAfter(now)
          ? candidate
          : DateTime(
              base.year, base.month, base.day + 1, time.hour, time.minute);
    });
  }

  Future<void> _selectDateTime() async {
    final now = DateTime.now();
    // If the saved alarm time is in the past, default the picker to Now
    // to make it easier to schedule for the future.
    final initialDate = _alarmTime.isBefore(now) ? now : _alarmTime;

    // Ensure firstDate captures today correctly even if slightly shifted
    final firstDate = DateTime(now.year, now.month, now.day);

    final date = await NeumorphicDateTimePicker.showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: now.add(const Duration(days: 365)),
    );

    if (date != null && mounted) {
      final time = await NeumorphicDateTimePicker.showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(_alarmTime),
      );

      if (time != null && mounted) {
        setState(() {
          _timeBeforePreset = null;
          _morningPresetSelected = null;
          _alarmTime = DateTime(
            date.year,
            date.month,
            date.day,
            time.hour,
            time.minute,
          );
        });
      }
    }
  }

  Future<void> _startRecording() async {
    final started = await _audioService.startRecording();
    if (!mounted) return;
    if (started) {
      setState(() => _isRecording = true);
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              trOrFallback(
                'note.recordPermissionError',
                'Ses kaydı başlatılamadı. İzinleri kontrol edin.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _stopRecording() async {
    final path = await _audioService.stopRecording();
    if (!mounted) return;
    if (path != null) {
      setState(() {
        _voiceNotePath = path;
        _isRecording = false;
      });
    } else {
      setState(() => _isRecording = false);
    }
  }

  Future<void> _cancelRecording() async {
    await _audioService.cancelRecording();
    if (!mounted) return;
    setState(() => _isRecording = false);
  }

  Future<void> _pickImage() async {
    await _showMediaSourcePicker(
      title: trOrFallback('note.selectPhotoTitle', 'Fotoğraf Seç'),
      cameraLabel: trOrFallback('note.takePhoto', 'Resim Çek'),
      galleryLabel: trOrFallback('note.chooseFromGallery', 'Galeriden Seç'),
      onSource: _pickImageFromSource,
    );
  }

  Future<void> _pickImageFromSource(ImageSource source) async {
    try {
      final result = await _imagePicker.pickImage(
        source: source,
        maxWidth: 2048,
        maxHeight: 2048,
        imageQuality: 90,
      );
      if (result != null) {
        setState(() {
          _imagePaths.add(result.path);
        });
      }
    } catch (e) {
      AppLogger.log('Error picking image: $e');
    }
  }

  Future<void> _pickVideo() async {
    await _showMediaSourcePicker(
      title: trOrFallback('note.selectVideoTitle', 'Video Seç'),
      cameraLabel: trOrFallback('note.recordVideo', 'Video Çek'),
      galleryLabel: trOrFallback('note.chooseFromGallery', 'Galeriden Seç'),
      onSource: (source) async {
        try {
          final result = await _imagePicker.pickVideo(source: source);
          if (result != null && mounted) {
            setState(() => _videoPaths.add(result.path));
          }
        } catch (e) {
          AppLogger.log('Error picking video: $e');
        }
      },
    );
  }

  Future<void> _showMediaSourcePicker({
    required String title,
    required String cameraLabel,
    required String galleryLabel,
    required Future<void> Function(ImageSource) onSource,
  }) async {
    final source = await _sourceSheet(title, cameraLabel, galleryLabel);
    if (source != null && mounted) await onSource(source);
  }

  Future<void> _pickCustomContactImage() async {
    final source = await _sourceSheet(
      trOrFallback('note.selectPhotoTitle', 'Fotoğraf Seç'),
      trOrFallback('note.takePhoto', 'Resim Çek'),
      trOrFallback('note.chooseFromGallery', 'Galeriden Seç'),
      canRecalibrate: _customImagePath != null,
    );
    if (source == null || !mounted) return;
    final result = await _imagePicker.pickImage(
      source: source,
      maxWidth: 2048,
      maxHeight: 2048,
      imageQuality: 90,
    );
    if (result == null || !mounted) return;
    final path = await CallerAvatarCalibrationDialog.show(
      context,
      imagePath: result.path,
    );
    if (path != null && mounted) _applyCustomAvatarPath(path);
  }

  Future<ImageSource?> _sourceSheet(
    String title,
    String cameraLabel,
    String galleryLabel, {
    bool canRecalibrate = false,
  }) {
    return showAttachmentSourceSheet<ImageSource>(
      context,
      title: title,
      options: [
        (value: ImageSource.camera, icon: Icons.camera_alt, label: cameraLabel),
        (
          value: ImageSource.gallery,
          icon: Icons.photo_library,
          label: galleryLabel,
        ),
      ],
      extraAction: canRecalibrate
          ? Builder(
              builder: (sheetContext) => TextButton.icon(
                onPressed: () async {
                  Navigator.pop(sheetContext);
                  await _recalibrateCurrentCustomImage();
                },
                style: TextButton.styleFrom(foregroundColor: Colors.pinkAccent),
                icon: const Icon(Icons.crop_rotate_rounded),
                label: Text('note.recalibratePhoto'.tr()),
              ),
            )
          : null,
    );
  }

  void _applyCustomAvatarPath(String calibratedPath) {
    final previousPath = _customImagePath;
    if (previousPath != null &&
        previousPath != calibratedPath &&
        !previousPath.startsWith('assets/')) {
      FileImage(File(previousPath)).evict();
    }
    setState(() {
      _customImagePath = calibratedPath;
      _selectedContact = null;
    });
  }

  Future<void> _recalibrateCurrentCustomImage() async {
    final currentPath = _customImagePath;
    if (currentPath == null || !mounted) return;
    final calibratedPath = await CallerAvatarCalibrationDialog.show(
      context,
      imagePath: currentPath,
    );
    if (calibratedPath != null && mounted) {
      _applyCustomAvatarPath(calibratedPath);
    }
  }

  void _addLink() {
    final uri = normalizeNoteWebLink(_linkController.text);
    if (uri == null) {
      _showLinkError('note.invalidLink', 'Geçersiz bağlantı');
      return;
    }
    setState(() {
      _links.add(uri.toString());
      _linkController.clear();
    });
  }

  Future<void> _openSavedLink(String rawLink) async {
    if (normalizeNoteWebLink(rawLink) == null) {
      _showLinkError('note.invalidLink', 'Geçersiz bağlantı');
      return;
    }
    final opened = await openNoteWebLink(rawLink);
    if (!opened && mounted) {
      _showLinkError('call.linkOpenError', 'Link açılamadı');
    }
  }

  void _showLinkError(String key, String fallback) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(trOrFallback(key, fallback))),
    );
  }

  void _removeLink(int index) {
    setState(() {
      _links.removeAt(index);
    });
  }

  void _removeImage(int index) {
    setState(() {
      _imagePaths.removeAt(index);
    });
  }

  void _removeVideo(int index) {
    final removedPath = _videoPaths[index];
    setState(() {
      _videoPaths.removeAt(index);
    });
    _thumbnailFutures.remove(removedPath);
  }

  void _removeVoiceNote() {
    setState(() {
      _voiceNotePath = null;
    });
  }

  Future<void> _stopActiveAudio() async {
    if (_isPlayingVoice || _isPlayingAudio) {
      await _audioService.stop();
      if (mounted) {
        setState(() {
          _isPlayingVoice = false;
          _isPlayingAudio = false;
        });
      }
    }
    if (_isRecording) {
      await _cancelRecording();
    }
  }

  bool _hasDraftContent() {
    final callerName = _callerNameController.text.trim();
    final callerChanged =
        callerName.isNotEmpty && callerName != _initialCallerName.trim();
    return _titleController.text.trim().isNotEmpty ||
        callerChanged ||
        _textContentController.text.trim().isNotEmpty ||
        _linkController.text.trim().isNotEmpty ||
        _links.isNotEmpty ||
        _imagePaths.isNotEmpty ||
        _videoPaths.isNotEmpty ||
        _voiceNotePath != null ||
        _audioFilePath != null ||
        _customImagePath != null ||
        _isRecording;
  }

  Future<void> _confirmAndDeleteNote() async {
    if (_isSaving || _isDeleting) return;
    if (_isEditing && widget.existingNote != null) {
      final trashEnabled = await TrashPreferences().enabled;
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('note.deleteTitle'.tr()),
          content: Text(
            (trashEnabled ? 'recovery.moveConfirm' : 'trash.delete_body').tr(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('picker.cancel'.tr()),
            ),
            TextButton(
              key: const Key('note_editor_delete_confirm'),
              onPressed: () => Navigator.pop(dialogContext, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
              child: Text('note.delete'.tr()),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      setState(() => _isDeleting = true);
      final messenger = ScaffoldMessenger.of(context);
      final navigator = Navigator.of(context);
      final cubit = context.read<NoteCubit>();
      final noteId = widget.existingNote!.id;

      await _stopActiveAudio();
      final ok = await cubit.deleteNote(noteId);
      if (!ok) {
        if (mounted) setState(() => _isDeleting = false);
        if (messenger.mounted) {
          messenger.hideCurrentSnackBar();
          messenger.showSnackBar(
            SnackBar(content: Text('recovery.deleteFailed'.tr())),
          );
        }
        return;
      }

      if (messenger.mounted) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text('recovery.deleted'.tr()),
            action: cubit.canUndoDeletion(noteId)
                ? SnackBarAction(
                    label: 'recovery.undo'.tr(),
                    onPressed: () async {
                      var restored = false;
                      try {
                        restored = await cubit.restoreTrashedNote(noteId);
                      } catch (_) {}
                      if (!messenger.mounted) return;
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            (restored
                                    ? 'recovery.restored'
                                    : 'recovery.restoreFailed')
                                .tr(),
                          ),
                        ),
                      );
                    },
                  )
                : null,
          ),
        );
      }
      if (mounted) {
        await navigator.maybePop(false);
      }
      return;
    }

    if (!_hasDraftContent()) {
      await Navigator.of(context).maybePop(false);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('note.discardDraftTitle'.tr()),
        content: Text('note.discardDraftConfirm'.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('picker.cancel'.tr()),
          ),
          TextButton(
            key: const Key('note_editor_delete_confirm'),
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
            child: Text('note.delete'.tr()),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      setState(() => _isDeleting = true);
      await _stopActiveAudio();
      if (mounted) Navigator.of(context).pop(false);
    }
  }

  Future<void> _saveNote() async {
    if (_isSaving || _isDeleting || !_formKey.currentState!.validate()) return;
    if (_repeatType == 'weekly' && _selectedWeekDays.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('note.selectDays'.tr())));
      return;
    }

    setState(() => _isSaving = true);
    try {
      if (await _persistNote()) {
        if (mounted) Navigator.pop(context);
        return;
      }
    } catch (error, stackTrace) {
      AppLogger.error('Editor save failed', error, stackTrace);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:
            Text((_isEditing ? 'note.errorUpdate' : 'note.errorSave').tr()),
      ));
    }
  }

  Future<bool> _persistNote() async {
    final noteCubit = context.read<NoteCubit>();
    final contactId = _selectedContact?.id ?? TemplateContacts.customContactId;
    final contactName = _callerNameController.text.isNotEmpty
        ? _callerNameController.text
        : (_selectedContact?.name.tr() ?? 'contact.custom'.tr());
    final selectedImagePath = _selectedContact?.imagePath ?? _customImagePath;
    final existing = widget.existingNote;
    final savedAvatarPath = existing?.notificationAvatarPath;
    final canReuseAvatar = existing != null &&
        existing.contactId == contactId &&
        existing.contactImagePath == selectedImagePath &&
        savedAvatarPath != null &&
        !savedAvatarPath.startsWith('assets/') &&
        await File(savedAvatarPath).exists() &&
        (selectedImagePath == null ||
            selectedImagePath.startsWith('assets/') ||
            await File(selectedImagePath).exists());
    final preparedAvatar = canReuseAvatar
        ? PreparedCallerAvatar(
            displayImagePath: selectedImagePath,
            notificationImagePath: savedAvatarPath,
          )
        : await _callerAvatarService.prepare(selectedImagePath);
    if (!mounted) return false;
    final contactImagePath = preparedAvatar.displayImagePath;
    final notificationAvatarPath = preparedAvatar.notificationImagePath;

    // Legacy storage keeps note title synchronized with caller name.
    final title = contactName;

    final repeatDays = _repeatDays;
    final monthlyDay = _repeatType == 'monthly' ? _monthlyDay : null;

    if (_isEditing) {
      final updatedNote = widget.existingNote!.copyWith(
        isEnabled: shouldEnableEditedNote(widget.existingNote!,
            alarmTime: _alarmTime,
            repeatDays: repeatDays,
            monthlyDay: monthlyDay),
        title: title,
        textContent: _textContentController.text.trim().isNotEmpty
            ? _textContentController.text.trim()
            : null,
        clearTextContent: _textContentController.text.trim().isEmpty,
        readerVoiceName: _readerVoiceName,
        readerVoiceLocale: _readerVoiceLocale,
        clearReaderVoice: _readerVoiceName == null,
        voiceNotePath: _voiceNotePath,
        clearVoiceNotePath: _voiceNotePath == null,
        audioFilePath: _audioFilePath,
        clearAudioFilePath: _audioFilePath == null,
        imagePaths: _imagePaths.isNotEmpty ? _imagePaths : null,
        clearImagePaths: _imagePaths.isEmpty,
        videoPaths: _videoPaths.isNotEmpty ? _videoPaths : null,
        clearVideoPaths: _videoPaths.isEmpty,
        links: _links.isNotEmpty ? _links : null,
        clearLinks: _links.isEmpty,
        contactId: contactId,
        contactName: contactName,
        contactImagePath: contactImagePath,
        notificationAvatarPath: notificationAvatarPath,
        alarmTime: _alarmTime,
        ringtonePath: _ringtonePath,
        repeatDays: repeatDays,
        clearRepeatDays: repeatDays == null,
        monthlyDay: monthlyDay,
        clearMonthlyDay: monthlyDay == null,
        deliveryMode: _deliveryMode,
        isPinned: _isPinned,
        colorPalette: _noteColorPalette,
        clearColorPalette: _noteColorPalette == null,
        titleColorPalette: _titleColorPalette,
        clearTitleColorPalette: _titleColorPalette == null,
        updatedAt: DateTime.now(),
      );
      return noteCubit.updateNote(updatedNote, waitForAlarmSync: false);
    }

    final note = await noteCubit.createNote(
      readerVoiceName: _readerVoiceName,
      readerVoiceLocale: _readerVoiceLocale,
      title: title,
      textContent: _textContentController.text.trim().isNotEmpty
          ? _textContentController.text.trim()
          : null,
      voiceNotePath: _voiceNotePath,
      audioFilePath: _audioFilePath,
      imagePaths: _imagePaths.isNotEmpty ? _imagePaths : null,
      videoPaths: _videoPaths.isNotEmpty ? _videoPaths : null,
      links: _links.isNotEmpty ? _links : null,
      contactId: contactId,
      contactName: contactName,
      contactImagePath: contactImagePath,
      notificationAvatarPath: notificationAvatarPath,
      alarmTime: _alarmTime,
      ringtonePath: _ringtonePath,
      repeatDays: repeatDays,
      monthlyDay: monthlyDay,
      deliveryMode: _deliveryMode,
      isPinned: _isPinned,
      colorPalette: _noteColorPalette,
      titleColorPalette: _titleColorPalette,
    );
    return note != null;
  }

  Widget _buildContactSelector() {
    final prefs = VoiceCustomizationService().current;
    final selectedPalette = _titleColorPalette == null
        ? prefs.titleColorPalette
        : NoteTextColorPalette.fromStorage(_titleColorPalette);
    final titleBg = Theme.of(context).brightness == Brightness.dark
        ? selectedPalette.darkBg
        : selectedPalette.lightBg;
    final titleFg = Theme.of(context).brightness == Brightness.dark
        ? selectedPalette.darkText
        : selectedPalette.lightText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          trOrFallback('note.callerTitle', 'Arayan kişi - Not Başlığı'),
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color:
                Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black87,
          ),
        ),
        const SizedBox(height: 16),
        // Caller Name Input Field
        Neumorphic(
          style: NeumorphicStyle(
            depth: -4,
            intensity: 0.8,
            color: titleBg,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: TextFormField(
            controller: _callerNameController,
            minLines: 1,
            maxLines: 2,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: titleFg,
              height: 1.25,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: 'note.callerNameHint'.tr(),
              hintStyle: const TextStyle(
                color: Colors.grey,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              NeumorphicIconButton(
                key: const Key('editor_title_color_default'),
                isPremium: true,
                icon: Icons.auto_awesome_rounded,
                iconColor: Theme.of(context).iconTheme.color,
                tooltip: trOrFallback('noteColor.useDefault', 'Varsayılan'),
                depth: _titleColorPalette == null ? -2 : 2,
                onPressed: () async {
                  if (!await ensurePremiumAccess(Navigator.of(context),
                          service: widget.premiumService) ||
                      !mounted) {
                    return;
                  }
                  setState(() => _titleColorPalette = null);
                },
              ),
              const SizedBox(width: 8),
              for (final palette in NoteTextColorPalette.values) ...[
                NeumorphicColorSwatch(
                  key: Key('editor_title_color_${palette.storageValue}'),
                  color: palette.swatch,
                  selected: _titleColorPalette == palette.storageValue,
                  tooltip:
                      trOrFallback(palette.labelKey, palette.fallbackLabel),
                  onTap: () async {
                    if (!await ensurePremiumAccess(Navigator.of(context),
                            service: widget.premiumService) ||
                        !mounted) {
                      return;
                    }
                    setState(() => _titleColorPalette = palette.storageValue);
                  },
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 140,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            children: [
              // Custom image option (Özel)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: GestureDetector(
                  onTap: _pickCustomContactImage,
                  child: Neumorphic(
                    style: NeumorphicStyle(
                      depth: 4,
                      intensity: 0.6,
                      color: Theme.of(context)
                          .scaffoldBackgroundColor, // Explicit theme color
                      boxShape: NeumorphicBoxShape.roundRect(
                        BorderRadius.circular(32),
                      ),
                      border: NeumorphicBorder(
                        color: _customImagePath != null
                            ? Colors.pinkAccent
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                    padding: const EdgeInsets.all(8),
                    child: SizedBox(
                      width: 90,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (_customImagePath != null)
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(35),
                                  child: Image.file(
                                    File(_customImagePath!),
                                    width: 70,
                                    height: 70,
                                    fit: BoxFit.cover,
                                    cacheWidth: 140,
                                  ),
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: GestureDetector(
                                    onTap: _recalibrateCurrentCustomImage,
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: const BoxDecoration(
                                        color: Colors.pinkAccent,
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.crop_rotate_rounded,
                                        size: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else
                            Container(
                              width: 70,
                              height: 70,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.grey.shade200,
                              ),
                              child: const Icon(
                                Icons.add_photo_alternate,
                                size: 32,
                                color: Colors.pinkAccent,
                              ),
                            ),
                          const SizedBox(height: 8),
                          Text(
                            'contact.customLabel'.tr(),
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Template contacts
              ...TemplateContacts.all.map(
                (contact) => Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: GestureDetector(
                    onTap: () {
                      setState(() {
                        // Auto-update title if it matches any contact name or is empty
                        final currentTitle = _titleController.text.trim();
                        final isContactName = currentTitle.isEmpty ||
                            TemplateContacts.all.any(
                              (c) => c.name == currentTitle,
                            );

                        if (isContactName) {
                          _titleController.text = contact.name.tr();
                        }

                        _selectedContact = contact;
                        _customImagePath = null;
                        _callerNameController.text =
                            contact.name.tr(); // Auto-fill name
                      });
                    },
                    child: Neumorphic(
                      style: NeumorphicStyle(
                        depth: 4,
                        intensity: 0.6,
                        color: Theme.of(context)
                            .scaffoldBackgroundColor, // Explicit theme color
                        boxShape: NeumorphicBoxShape.roundRect(
                          BorderRadius.circular(32),
                        ),
                        border: NeumorphicBorder(
                          color: _selectedContact?.id == contact.id
                              ? Colors.pinkAccent
                              : Colors.transparent,
                          width: 3,
                        ),
                      ),
                      padding: const EdgeInsets.all(8),
                      child: SizedBox(
                        width: 90,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(35),
                              child: Image.asset(
                                contact.imagePath,
                                width: 70,
                                height: 70,
                                fit: BoxFit.cover,
                                cacheWidth: 140,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              contact.name.tr(),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _pickVoiceNoteFile() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.audio,
      );

      if (file != null && mounted) {
        final pickedPath = file.path ?? file.xFile.path;
        if (pickedPath.isEmpty) return;
        setState(() {
          _audioFilePath = pickedPath;
        });
      }
    } catch (e) {
      AppLogger.log('Error picking audio file: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('${'note.errorPick'.tr()} $e')));
      }
    }
  }

  void _removeAudioFile() {
    setState(() {
      _audioFilePath = null;
      _isPlayingAudio = false;
    });
    _audioService.stop();
  }

  Future<void> _playVoiceNote() async {
    if (_voiceNotePath == null) return;
    setState(() {
      _isPlayingVoice = true;
      _isPlayingAudio = false;
    });
    await _audioService.play(_voiceNotePath!);
  }

  Future<void> _stopVoiceNote() async {
    await _audioService.stop();
    if (mounted) setState(() => _isPlayingVoice = false);
  }

  Future<void> _playAudioFile() async {
    if (_audioFilePath == null) return;
    setState(() {
      _isPlayingAudio = true;
      _isPlayingVoice = false;
    });
    await _audioService.play(_audioFilePath!);
  }

  Future<void> _stopAudioFile() async {
    await _audioService.stop();
    if (mounted) setState(() => _isPlayingAudio = false);
  }

  Future<Uint8List?> _generateThumbnail(String videoPath) async {
    return _thumbnailFutures.putIfAbsent(videoPath, () async {
      try {
        return await generateVideoThumbnailData(videoPath);
      } catch (e) {
        AppLogger.log('Error generating thumbnail: $e');
        return null;
      }
    });
  }

  Future<void> _showVoiceSourcePicker() async {
    final source = await showAttachmentSourceSheet<_VoiceSource>(
      context,
      title: 'note.addVoiceNote'.tr(),
      options: [
        (
          value: _VoiceSource.recording,
          icon: Icons.mic,
          label: 'note.recordAudioSource'.tr(),
        ),
        (
          value: _VoiceSource.file,
          icon: Icons.audio_file,
          label: 'note.pickAudioSource'.tr(),
        ),
      ],
    );
    if (!mounted) return;
    switch (source) {
      case _VoiceSource.recording:
        await _startRecording();
      case _VoiceSource.file:
        await _pickVoiceNoteFile();
      case null:
        break;
    }
  }

  Widget _buildVoiceRecorder() {
    return Column(
      children: [
        if (_isRecording)
          GestureDetector(
            onTap: _stopRecording,
            onLongPress: _cancelRecording,
            child: Neumorphic(
              style: NeumorphicStyle(
                depth: -2,
                intensity: 0.8,
                color: Colors.red.shade50,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(12),
                ),
                border: const NeumorphicBorder(color: Colors.red, width: 1),
              ),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  const NeumorphicIconBadge(
                    icon: Icons.stop,
                    iconColor: Colors.pinkAccent,
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text('note.recordStop'.tr())),
                ],
              ),
            ),
          )
        else
          AttachmentSourceButton(
            icon: Icons.mic,
            label: 'note.addVoiceNote'.tr(),
            onPressed: _showVoiceSourcePicker,
          ),
        if (_voiceNotePath != null) ...[
          const SizedBox(height: 12),
          _buildVoiceAttachment(
            path: _voiceNotePath!,
            icon: Icons.mic,
            playing: _isPlayingVoice,
            onPlay: _playVoiceNote,
            onStop: _stopVoiceNote,
            onRemove: _removeVoiceNote,
          ),
        ],
        if (_audioFilePath != null) ...[
          const SizedBox(height: 12),
          _buildVoiceAttachment(
            path: _audioFilePath!,
            icon: Icons.music_note,
            playing: _isPlayingAudio,
            onPlay: _playAudioFile,
            onStop: _stopAudioFile,
            onRemove: _removeAudioFile,
          ),
        ],
      ],
    );
  }

  Widget _buildVoiceAttachment({
    required String path,
    required IconData icon,
    required bool playing,
    required VoidCallback onPlay,
    required VoidCallback onStop,
    required VoidCallback onRemove,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.pink.shade50,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          NeumorphicIconBadge(icon: icon, iconColor: Colors.pinkAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              path.split('/').last,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.black87),
            ),
          ),
          NeumorphicIconButton(
            onPressed: playing ? onStop : onPlay,
            icon: playing ? Icons.pause : Icons.play_arrow,
            iconColor: Colors.pinkAccent,
            size: 20,
            iconSize: 18,
            padding: const EdgeInsets.all(5),
            radius: 9,
          ),
          NeumorphicIconButton(
            onPressed: onStop,
            icon: Icons.stop,
            iconColor: Colors.pinkAccent,
            size: 20,
            iconSize: 18,
            padding: const EdgeInsets.all(5),
            radius: 9,
          ),
          NeumorphicIconButton(
            onPressed: onRemove,
            icon: Icons.delete,
            iconColor: Colors.red,
            size: 20,
            iconSize: 18,
            padding: const EdgeInsets.all(5),
            radius: 9,
          ),
        ],
      ),
    );
  }

  Widget _buildMediaSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'note.addMedia'.tr(),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: NeumorphicButton(
                onPressed: _pickImage,
                style: NeumorphicStyle(
                  depth: 4,
                  intensity: 0.6,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShape: NeumorphicBoxShape.roundRect(
                    BorderRadius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const NeumorphicIconBadge(
                      icon: Icons.image,
                      iconColor: Colors.pinkAccent,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'note.image'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: NeumorphicButton(
                key: const ValueKey('editor-add-video'),
                onPressed: _pickVideo,
                style: NeumorphicStyle(
                  depth: 4,
                  intensity: 0.6,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShape: NeumorphicBoxShape.roundRect(
                    BorderRadius.circular(12),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const NeumorphicIconBadge(
                      icon: Icons.videocam,
                      iconColor: Colors.pinkAccent,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'note.video'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        // Show added media
        if (_imagePaths.isNotEmpty || _videoPaths.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: 80,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ..._imagePaths.asMap().entries.map(
                      (entry) => Stack(
                        children: [
                          Neumorphic(
                            style: NeumorphicStyle(
                              depth: 4,
                              boxShape: NeumorphicBoxShape.roundRect(
                                BorderRadius.circular(8),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.file(
                                File(entry.value),
                                width: 80,
                                height: 80,
                                fit: BoxFit.cover,
                                cacheWidth: 160,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 12,
                            child: GestureDetector(
                              onTap: () => _removeImage(entry.key),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.red,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ..._videoPaths.asMap().entries.map(
                      (entry) => Stack(
                        children: [
                          Neumorphic(
                            style: NeumorphicStyle(
                              depth: 4,
                              boxShape: NeumorphicBoxShape.roundRect(
                                BorderRadius.circular(8),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 80,
                                height: 80,
                                color: Colors.grey.shade300,
                                child: FutureBuilder<Uint8List?>(
                                  future: _generateThumbnail(entry.value),
                                  builder: (context, snapshot) {
                                    if (snapshot.hasData &&
                                        snapshot.data != null) {
                                      return Image.memory(
                                        snapshot.data!,
                                        width: 80,
                                        height: 80,
                                        fit: BoxFit.cover,
                                        cacheWidth: 160,
                                      );
                                    }
                                    return const Icon(
                                      Icons.videocam,
                                      size: 40,
                                      color: Colors.grey,
                                    );
                                  },
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 12,
                            child: GestureDetector(
                              onTap: () => _removeVideo(entry.key),
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: const BoxDecoration(
                                  color: Colors.red,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.close,
                                  size: 12,
                                  color: Colors.white,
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
        ],
      ],
    );
  }

  Widget _buildLinksSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'note.links'.tr(),
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).textTheme.bodyLarge?.color,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: Neumorphic(
                style: NeumorphicStyle(
                  depth: -4,
                  intensity: 0.6,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShape: NeumorphicBoxShape.roundRect(
                    BorderRadius.circular(12),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TextField(
                  focusNode: _linkFocusNode,
                  controller: _linkController,
                  decoration: InputDecoration(
                    hintText: 'note.linkHint'.tr(),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            NeumorphicButton(
              onPressed: _addLink,
              style: NeumorphicStyle(
                depth: 4,
                intensity: 0.6,
                color: Theme.of(context).scaffoldBackgroundColor,
                boxShape: NeumorphicBoxShape.circle(),
              ),
              padding: const EdgeInsets.all(12),
              child: const Icon(Icons.add, color: Colors.pinkAccent),
            ),
          ],
        ),
        if (_links.isNotEmpty) ...[
          const SizedBox(height: 12),
          ...List.generate(_links.length, (index) {
            return Neumorphic(
              margin: const EdgeInsets.only(bottom: 8),
              style: NeumorphicStyle(
                depth: 2,
                intensity: 0.6,
                color: Colors.blue.shade50,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(8),
                ),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.link, size: 16, color: Colors.blue),
                  const SizedBox(width: 8),
                  Expanded(
                    child: InkWell(
                      onTap: () => _openSavedLink(_links[index]),
                      child: Text(
                        _links[index],
                        style: const TextStyle(color: Colors.blue),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _removeLink(index),
                    child: const Icon(
                      Icons.close,
                      size: 16,
                      color: Colors.grey,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  /// Build repeat selector with same style as alarm time section
  Widget _buildRepeatSelector() {
    final repeatOptions = {
      'none': 'note.repeatNone'.tr(),
      'daily': 'note.repeatDaily'.tr(),
      'weekly': 'note.repeatWeekly'.tr(),
      'monthly': 'note.repeatMonthly'.tr(),
    };

    // Generate localized weekdays starting from Monday
    final weekDays = List.generate(7, (index) {
      final date = DateTime(2026, 1, 5 + index); // Jan 5 2026 is Monday
      return DateFormat.E(context.locale.toString()).format(date);
    });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NeumorphicButton(
          key: const ValueKey('note-repeat-picker'),
          onPressed: () {
            showModalBottomSheet(
              context: context,
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              builder: (context) => StatefulBuilder(
                builder: (context, setModalState) => Padding(
                  padding: const EdgeInsets.all(20),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'note.repeatTitle'.tr(),
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 20),
                        ...repeatOptions.entries.map(
                          (entry) => Neumorphic(
                            margin: const EdgeInsets.only(bottom: 8),
                            style: NeumorphicStyle(
                              depth: _repeatType == entry.key ? -2 : 2,
                              color: Theme.of(context).scaffoldBackgroundColor,
                              boxShape: NeumorphicBoxShape.roundRect(
                                BorderRadius.circular(10),
                              ),
                            ),
                            child: ListTile(
                              title: Text(entry.value),
                              trailing: _repeatType == entry.key
                                  ? const Icon(
                                      Icons.check,
                                      color: Colors.pinkAccent,
                                    )
                                  : null,
                              onTap: () {
                                setState(() => _repeatType = entry.key);
                                setModalState(() {});
                                if (entry.key != 'weekly' &&
                                    entry.key != 'monthly') {
                                  Navigator.pop(context);
                                }
                              },
                            ),
                          ),
                        ),
                        // Show weekday picker for weekly option
                        if (_repeatType == 'weekly') ...[
                          const SizedBox(height: 16),
                          Text(
                            'note.selectDays'.tr(),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              color: Colors.grey,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            children: List.generate(7, (index) {
                              final isSelected = _selectedWeekDays.contains(
                                index,
                              );
                              return NeumorphicButton(
                                onPressed: () {
                                  setState(() {
                                    if (isSelected) {
                                      _selectedWeekDays.remove(index);
                                    } else {
                                      _selectedWeekDays.add(index);
                                    }
                                  });
                                  setModalState(() {});
                                },
                                style: NeumorphicStyle(
                                  depth: isSelected ? -2 : 2,
                                  color: isSelected
                                      ? Colors.pinkAccent.withValues(alpha: 0.2)
                                      : Theme.of(context)
                                          .scaffoldBackgroundColor,
                                  boxShape: NeumorphicBoxShape.roundRect(
                                    BorderRadius.circular(8),
                                  ),
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                child: Text(
                                  weekDays[index],
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.pinkAccent
                                        : Theme.of(context)
                                            .textTheme
                                            .bodyLarge
                                            ?.color
                                            ?.withValues(alpha: 0.7),
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.normal,
                                  ),
                                ),
                              );
                            }),
                          ),
                        ],
                        if (_repeatType == 'monthly') ...[
                          const SizedBox(height: 16),
                          DropdownButtonFormField<int>(
                            key: const ValueKey('note-monthly-day'),
                            initialValue: _monthlyDay,
                            decoration: InputDecoration(
                              labelText: 'note.monthlyDay'.tr(),
                              helperText: 'note.monthlyDayHelp'.tr(),
                              helperMaxLines: 2,
                            ),
                            items: [
                              for (var day = 1; day <= 31; day++)
                                DropdownMenuItem(
                                  value: day,
                                  child: Text(_formatMonthDay(day)),
                                ),
                            ],
                            onChanged: (day) {
                              setState(() => _selectedMonthlyDay = day);
                            },
                          ),
                        ],
                        if (_repeatType == 'weekly' ||
                            _repeatType == 'monthly') ...[
                          const SizedBox(height: 16),
                          Center(
                            child: NeumorphicButton(
                              onPressed: () => Navigator.pop(context),
                              style: NeumorphicStyle(
                                depth: 4,
                                color: Colors.pinkAccent,
                                boxShape: NeumorphicBoxShape.roundRect(
                                  BorderRadius.circular(10),
                                ),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 32,
                                vertical: 12,
                              ),
                              child: Text(
                                'note.ok'.tr(),
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
          style: NeumorphicStyle(
            depth: 4,
            intensity: 0.6,
            color: Theme.of(context).scaffoldBackgroundColor,
            boxShape: NeumorphicBoxShape.roundRect(BorderRadius.circular(12)),
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              NeumorphicIconBadge(
                icon: Icons.repeat,
                iconColor: Colors.pinkAccent,
                size: 28,
                iconSize: 20,
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'note.repeat'.tr(),
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  Text(
                    _getRepeatDisplayText(),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              const NeumorphicIconBadge(
                icon: Icons.chevron_right,
                iconColor: Colors.grey,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _getRepeatDisplayText() {
    switch (_repeatType) {
      case 'daily':
        return 'note.repeatDaily'.tr();
      case 'monthly':
        return 'note.monthlySummary'.tr(args: [_formatMonthDay(_monthlyDay)]);
      case 'weekly':
        if (_selectedWeekDays.isEmpty) return 'note.weeklyHint'.tr();
        final formatter = DateFormat.E(context.locale.toString());
        final selectedNames = _selectedWeekDays
            .map((i) => formatter.format(DateTime(2026, 1, 5 + i)))
            .join(', ');
        return selectedNames;
      default:
        return 'note.repeatNone'.tr();
    }
  }

  int get _monthlyDay => _selectedMonthlyDay ?? _alarmTime.day;

  String _formatMonthDay(int day) =>
      NumberFormat.decimalPattern(context.locale.toString()).format(day);

  List<int>? get _repeatDays => switch (_repeatType) {
        'monthly' => const [RepeatUtils.monthlySentinel],
        'daily' => const [RepeatUtils.dailySentinel],
        'weekly' when _selectedWeekDays.isNotEmpty => [..._selectedWeekDays],
        _ => null,
      };

  Widget _buildContentToolbarChip({
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required NoteTextColorPalette palette,
    bool active = false,
    bool isPremium = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? palette.darkAccent : palette.lightAccent;
    // Every toolbar control gets one fixed neumorphic hit box. This keeps
    // glyphs centered and prevents differing icon metrics from shifting the
    // second (formatting) toolbar's baseline or wrap height.
    return SizedBox(
      width: 36,
      height: 36,
      child: Semantics(
        button: true,
        selected: active,
        label: label,
        child: NeumorphicIconButton(
          key: key,
          icon: icon,
          iconColor: accent,
          size: 20,
          iconSize: 18,
          padding: const EdgeInsets.all(8),
          tooltip: label,
          depth: active ? -2 : 2,
          isPremium: isPremium,
          onPressed: () {
            HapticFeedback.selectionClick();
            onTap();
          },
        ),
      ),
    );
  }

  NoteTextColorPalette _resolveActivePalette(
    UserCustomizationPreferences prefs,
  ) {
    if (_noteColorPalette != null && _noteColorPalette!.trim().isNotEmpty) {
      return NoteTextColorPalette.fromStorage(_noteColorPalette);
    }
    return prefs.noteTextColorPalette;
  }

  Future<void> _showNoteColorPickerSheet(
    UserCustomizationPreferences prefs,
  ) async {
    if (!await ensurePremiumAccess(Navigator.of(context),
            service: widget.premiumService) ||
        !mounted) {
      return;
    }
    final activePalette = _resolveActivePalette(prefs);
    final isUsingDefault =
        _noteColorPalette == null || _noteColorPalette!.trim().isEmpty;
    await showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    NeumorphicIconButton(
                      icon: Icons.palette_rounded,
                      iconColor: activePalette.swatch,
                      size: 20,
                      iconSize: 16,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            trOrFallback(
                              'noteColor.perNoteTitle',
                              'Bu Notun Rengi',
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            trOrFallback(
                              'noteColor.perNoteSubtitle',
                              'Sadece bu notun kart, düzenleyici ve arama ekranı rengini değiştirir.',
                            ),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    NeumorphicIconButton(
                      buttonKey: const Key('editor_color_default'),
                      icon: Icons.auto_awesome_rounded,
                      iconColor: prefs.noteTextColorPalette.swatch,
                      tooltip: trOrFallback(
                        'noteColor.useDefault',
                        'Varsayılan',
                      ),
                      size: 20,
                      iconSize: 16,
                      depth: isUsingDefault ? -2 : 2,
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        setState(() => _noteColorPalette = null);
                        if (sheetCtx.mounted) {
                          Navigator.pop(sheetCtx);
                        }
                      },
                    ),
                    for (final palette in NoteTextColorPalette.values)
                      NeumorphicColorSwatch(
                        buttonKey: Key(
                          'editor_color_${palette.storageValue}',
                        ),
                        color: palette.swatch,
                        selected: !isUsingDefault && activePalette == palette,
                        tooltip: trOrFallback(
                          palette.labelKey,
                          palette.fallbackLabel,
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(
                            () => _noteColorPalette = palette.storageValue,
                          );
                          if (sheetCtx.mounted) {
                            Navigator.pop(sheetCtx);
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _applyEditorLinePrefix(String prefix) {
    final updated = InteractiveNoteParser.applyLinePrefix(
      _textContentController.value,
      prefix,
    );
    setState(() {
      _textContentController.value = updated;
    });
    _contentFocusNode.requestFocus();
  }

  void _insertEditorSnippet(String snippet) {
    final updated = InteractiveNoteParser.insertSnippet(
      _textContentController.value,
      snippet,
    );
    setState(() {
      _textContentController.value = updated;
    });
    _contentFocusNode.requestFocus();
  }

  Future<void> _showEmojiPicker() async {
    final before = _textContentController.value;
    _contentFocusNode.unfocus();
    final emoji = await showNoteEmojiPicker(context);
    if (!mounted || emoji == null) return;
    final value = _textContentController.text == before.text
        ? before
        : _textContentController.value;
    setState(() {
      _textContentController.value =
          InteractiveNoteParser.insertSnippet(value, emoji);
    });
    _contentFocusNode.requestFocus();
  }

  Widget _buildInteractiveContentEditor() {
    return ValueListenableBuilder<UserCustomizationPreferences>(
      valueListenable: VoiceCustomizationService().notifier,
      builder: (context, prefs, _) {
        final palette = _resolveActivePalette(prefs);
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final textColor = isDark ? palette.darkText : palette.lightText;
        final accent = isDark ? palette.darkAccent : palette.lightAccent;
        final bgTint = isDark ? palette.darkBg : palette.lightBg;
        final borderColor = isDark ? palette.darkBorder : palette.lightBorder;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Note content heading
            Row(
              children: [
                Icon(Icons.edit_note_rounded, size: 20, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'note.content'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).textTheme.bodyLarge?.color ??
                          Colors.black87,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Interactive Markdown / Checklist / Color Formatting Toolbar
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _buildContentToolbarChip(
                    key: const Key('note_editor_emoji_btn'),
                    icon: Icons.emoji_emotions_outlined,
                    label: 'noteInteractive.toolbarEmoji'.tr(),
                    palette: palette,
                    onTap: _showEmojiPicker,
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('note_editor_expand_toggle'),
                    icon: _isContentExpanded
                        ? Icons.unfold_less_rounded
                        : Icons.unfold_more_rounded,
                    label: _isContentExpanded
                        ? trOrFallback(
                            'noteInteractive.collapseEditor',
                            'Normal',
                          )
                        : trOrFallback(
                            'noteInteractive.expandEditor',
                            'Genişlet',
                          ),
                    palette: palette,
                    active: _isContentExpanded,
                    onTap: () => setState(
                      () => _isContentExpanded = !_isContentExpanded,
                    ),
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('editor_note_color_btn'),
                    isPremium: true,
                    icon: Icons.palette_outlined,
                    label: trOrFallback('noteInteractive.toolbarColor', 'Renk'),
                    palette: palette,
                    onTap: () => _showNoteColorPickerSheet(prefs),
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('editor_toolbar_checklist'),
                    icon: Icons.check_box_outlined,
                    label: trOrFallback(
                      'noteInteractive.toolbarChecklist',
                      'Görev',
                    ),
                    palette: palette,
                    onTap: () => _applyEditorLinePrefix('☐ '),
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('editor_toolbar_bullet'),
                    icon: Icons.format_list_bulleted_rounded,
                    label: trOrFallback(
                      'noteInteractive.toolbarBullet',
                      'Madde',
                    ),
                    palette: palette,
                    onTap: () => _applyEditorLinePrefix('• '),
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('editor_toolbar_heading'),
                    icon: Icons.title_rounded,
                    label: trOrFallback(
                      'noteInteractive.toolbarHeading',
                      'Başlık',
                    ),
                    palette: palette,
                    onTap: () => _applyEditorLinePrefix('# '),
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('editor_toolbar_tag'),
                    icon: Icons.tag_rounded,
                    label: trOrFallback('noteInteractive.toolbarTag', 'Etiket'),
                    palette: palette,
                    onTap: () => _insertEditorSnippet('#'),
                  ),
                  const SizedBox(width: 6),
                  _buildContentToolbarChip(
                    key: const Key('editor_toolbar_time'),
                    icon: Icons.schedule_rounded,
                    label: trOrFallback('noteInteractive.toolbarTime', 'Saat'),
                    palette: palette,
                    onTap: () {
                      final now = DateTime.now();
                      final hh = now.hour.toString().padLeft(2, '0');
                      final mm = now.minute.toString().padLeft(2, '0');
                      _insertEditorSnippet('[$hh:$mm] ');
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Spacious writing canvas
            Neumorphic(
              style: NeumorphicStyle(
                depth: -4,
                intensity: 0.75,
                color: bgTint,
                boxShape: NeumorphicBoxShape.roundRect(
                  BorderRadius.circular(14),
                ),
                border: NeumorphicBorder(color: borderColor, width: 1.2),
              ),
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _textContentController,
                builder: (context, value, _) {
                  final rawText = value.text;
                  final trimmed = rawText.trim();
                  final words = trimmed.isEmpty
                      ? 0
                      : trimmed.split(RegExp(r'\s+')).length;
                  final chars = rawText.length;
                  final checklistStats = InteractiveNoteParser.checklistStats(
                    rawText,
                  );

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        key: const Key('note_editor_content_field'),
                        controller: _textContentController,
                        focusNode: _contentFocusNode,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        minLines: _isContentExpanded ? 14 : 8,
                        maxLines: _isContentExpanded ? 24 : 16,
                        cursorColor: accent,
                        style: TextStyle(
                          fontSize: 15.5,
                          height: 1.55,
                          color: textColor,
                          fontWeight: FontWeight.w500,
                        ),
                        decoration: InputDecoration(
                          hintText: trOrFallback(
                            'noteInteractive.contentHintRich',
                            'Notunuzu buraya yazın (TTS ile okunacak).\n• Yapılacak madde eklemek için araç çubuğunu kullanın\n• #etiket, link veya telefon numarası otomatik tıklanır',
                          ),
                          hintStyle: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: textColor.withValues(alpha: 0.45),
                          ),
                          border: InputBorder.none,
                          isCollapsed: false,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Divider(
                        height: 1,
                        color: borderColor.withValues(alpha: 0.65),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (checklistStats.hasChecklist) ...[
                            Icon(
                              checklistStats.isAllCompleted
                                  ? Icons.task_alt_rounded
                                  : Icons.checklist_rounded,
                              size: 14,
                              color: checklistStats.isAllCompleted
                                  ? Colors.teal.shade600
                                  : accent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${checklistStats.completed}/${checklistStats.total}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Text(
                              trOrFallback(
                                'noteInteractive.charWordStats',
                                '{words} kelime • {chars} karakter',
                              )
                                  .replaceAll('{words}', '$words')
                                  .replaceAll('{chars}', '$chars'),
                              style: TextStyle(
                                fontSize: 11,
                                color: textColor.withValues(alpha: 0.65),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          _isEditing ? 'note.editTitle'.tr() : 'note.newTitle'.tr(),
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color:
                Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black87,
          ),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Tooltip(
              message: 'note.deleteTitle'.tr(),
              child: TextButton.icon(
                key: const Key('note_editor_delete_btn'),
                onPressed:
                    (_isSaving || _isDeleting) ? null : _confirmAndDeleteNote,
                style: TextButton.styleFrom(
                  foregroundColor: Colors.red.shade600,
                  backgroundColor: Colors.red.shade600.withValues(alpha: 0.1),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 96),
                  child: Text(
                    'note.delete'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Informational banner showing what can be added
              if (!_isEditing &&
                  VoiceCustomizationService().current.showInfoBannerInEditor)
                const CollapsibleNoteContentInfoBanner(),

              if (!_isEditing &&
                  VoiceCustomizationService().current.showInfoBannerInEditor)
                const SizedBox(height: 20),

              _buildContactSelector(),
              const SizedBox(height: 24),
              _buildInteractiveContentEditor(),
              const SizedBox(height: 12),
              NoteReaderVoicePicker(
                name: _readerVoiceName,
                locale: _readerVoiceLocale,
                text: () => _textContentController.text.trim().isEmpty
                    ? _callerNameController.text
                    : _textContentController.text,
                onChanged: (name, locale) => setState(() {
                  _readerVoiceName = name;
                  _readerVoiceLocale = locale;
                }),
              ),
              const SizedBox(height: 12),
              NoteDeliverySwitch(
                key: const ValueKey('editor-note-delivery'),
                mode: _deliveryMode,
                onChanged: (mode) => setState(() => _deliveryMode = mode),
              ),
              SwitchListTile(
                key: const ValueKey('editor-note-pin'),
                contentPadding: EdgeInsets.zero,
                title: Text('note.pinToTop'.tr()),
                value: _isPinned,
                onChanged: (pinned) => setState(() => _isPinned = pinned),
              ),
              const SizedBox(height: 24),
              NeumorphicButton(
                onPressed: _selectDateTime,
                style: NeumorphicStyle(
                  depth: 4,
                  intensity: 0.6,
                  color: Theme.of(context).scaffoldBackgroundColor,
                  boxShape: NeumorphicBoxShape.roundRect(
                    BorderRadius.circular(12),
                  ),
                ),
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    const NeumorphicIconBadge(
                      icon: Icons.alarm,
                      iconColor: Colors.pinkAccent,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'note.alarmTime'.tr(),
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 12,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            DateFormat(
                              'd MMM yyyy, HH:mm',
                              context.locale.toString(),
                            ).format(_alarmTime),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(Icons.chevron_right, color: Colors.grey),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              if (_morningTime != null && _eveningTime != null) ...[
                NoteEditorTimePresets(
                  morningTime: _morningTime!,
                  eveningTime: _eveningTime!,
                  morningSelected: _morningPresetSelected == true,
                  eveningSelected: _morningPresetSelected == false,
                  onMorningChanged: (enabled) =>
                      _toggleTimePreset(true, enabled),
                  onEveningChanged: (enabled) =>
                      _toggleTimePreset(false, enabled),
                ),
                const SizedBox(height: 24),
              ],
              _buildRepeatSelector(),

              const SizedBox(height: 24),

              // Voice recorder
              Container(key: _voiceSectionKey, child: _buildVoiceRecorder()),

              const SizedBox(height: 24),

              // Media section
              Container(key: _mediaSectionKey, child: _buildMediaSection()),

              const SizedBox(height: 24),

              // Ringtone picker
              RingtonePickerWidget(
                compact: true,
                selectedRingtonePath: _ringtonePath,
                onRingtoneSelected: (path) {
                  setState(() => _ringtonePath = path);
                },
              ),

              const SizedBox(height: 24),

              // Links section
              Container(key: _linksSectionKey, child: _buildLinksSection()),

              const SizedBox(height: 88), // Extra space for FAB
            ],
          ),
        ),
      ),
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Semantics(
          button: true,
          label: 'note.save'.tr(),
          child: Tooltip(
            message: 'note.save'.tr(),
            child: Neumorphic(
              key: const Key('note_editor_save_fab'),
              style: const NeumorphicStyle(
                depth: 4,
                intensity: 0.7,
                color: Colors.pinkAccent,
                boxShape: NeumorphicBoxShape.circle(),
              ),
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: (_isSaving || _isDeleting) ? null : _saveNote,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Colors.pinkAccent, Colors.deepOrange],
                      ),
                    ),
                    child: _isSaving
                        ? const Center(
                            child: SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : const Icon(
                            Icons.check,
                            color: Colors.white,
                            size: 28,
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
    );
  }
}
