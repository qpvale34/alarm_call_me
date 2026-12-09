import 'dart:async';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

/// Service for recording and playing voice notes
class AudioRecordService {
  static final AudioRecordService _instance = AudioRecordService._internal();
  factory AudioRecordService() => _instance;

  AudioRecorder? _recorder;
  AudioPlayer? _player;
  final Uuid _uuid = const Uuid();
  StreamSubscription<void>? _playerCompleteSubscription;
  void Function()? _completionHandler;

  bool _isRecording = false;
  bool _isPlaying = false;
  String? _currentRecordingPath;

  AudioRecordService._internal();

  AudioPlayer _getPlayer() {
    if (_player case final player?) return player;
    final player = AudioPlayer();
    _playerCompleteSubscription = player.onPlayerComplete.listen((_) {
      _isPlaying = false;
      _completionHandler?.call();
    });
    return _player = player;
  }

  /// Check if currently recording
  bool get isRecording => _isRecording;

  /// Check if currently playing
  bool get isPlaying => _isPlaying;

  /// Get the audio directory path
  Future<String> get _audioDirectory async {
    final dir = await getApplicationDocumentsDirectory();
    final audioDir = Directory('${dir.path}/voice_notes');
    if (!await audioDir.exists()) {
      await audioDir.create(recursive: true);
    }
    return audioDir.path;
  }

  /// Start recording a voice note
  Future<bool> startRecording() async {
    try {
      final recorder = _recorder ??= AudioRecorder();
      if (await recorder.hasPermission()) {
        final dir = await _audioDirectory;
        final fileName = 'voice_${_uuid.v4()}.m4a';
        _currentRecordingPath = '$dir/$fileName';

        await recorder.start(
          const RecordConfig(
            encoder: AudioEncoder.aacLc,
            bitRate: 128000,
            sampleRate: 44100,
          ),
          path: _currentRecordingPath!,
        );

        _isRecording = true;
        return true;
      }
      return false;
    } catch (e) {
      _isRecording = false;
      return false;
    }
  }

  /// Stop recording and return the file path
  Future<String?> stopRecording() async {
    try {
      if (_isRecording) {
        final path = await _recorder?.stop();
        _isRecording = false;
        return path;
      }
      return null;
    } catch (e) {
      _isRecording = false;
      return null;
    }
  }

  /// Cancel recording without saving
  Future<void> cancelRecording() async {
    try {
      if (_isRecording) {
        await _recorder?.stop();
        _isRecording = false;

        // Delete the file
        if (_currentRecordingPath != null) {
          final file = File(_currentRecordingPath!);
          if (await file.exists()) {
            await file.delete();
          }
        }
      }
    } catch (e) {
      _isRecording = false;
    }
  }

  /// Play a voice note from file path
  Future<void> play(String filePath) async {
    try {
      if (_isPlaying) {
        await stop();
      }

      _isPlaying = true;
      await _getPlayer().play(
        kIsWeb ? UrlSource(filePath) : DeviceFileSource(filePath),
      );
    } catch (e) {
      _isPlaying = false;
    }
  }

  /// Stop playing
  Future<void> stop() async {
    try {
      await _player?.stop();
      _isPlaying = false;
    } catch (e) {
      _isPlaying = false;
    }
  }

  /// Pause playing
  Future<void> pause() async {
    try {
      await _player?.pause();
    } catch (e) {
      // Ignore
    }
  }

  /// Resume playing
  Future<void> resume() async {
    try {
      await _player?.resume();
    } catch (e) {
      // Ignore
    }
  }

  /// Set or clear playback completion callback
  void setCompletionHandler(void Function()? callback) {
    _completionHandler = callback;
  }

  /// Get recording amplitude (for visualization)
  Future<double> getAmplitude() async {
    try {
      if (_isRecording) {
        final amplitude = await _recorder!.getAmplitude();
        return amplitude.current;
      }
      return 0.0;
    } catch (e) {
      return 0.0;
    }
  }

  /// Delete a voice note file
  Future<bool> deleteVoiceNote(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) {
        await file.delete();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// Dispose resources
  Future<void> dispose() async {
    await _playerCompleteSubscription?.cancel();
    await _recorder?.dispose();
    await _player?.dispose();
    _recorder = null;
    _player = null;
    _isRecording = false;
    _isPlaying = false;
  }
}
