import 'dart:io';
import 'dart:math' as math;

import 'package:clock_analog/utils/localization_utils.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_neumorphic_plus/flutter_neumorphic.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

@immutable
class CalibrationWorkingImage {
  const CalibrationWorkingImage({
    required this.bytes,
    required this.width,
    required this.height,
  });

  final Uint8List bytes;
  final int width;
  final int height;
}

/// Decodes, normalizes EXIF orientation, and bounds the longest side to
/// [maxDimension] (default 1600 px) in a background isolate so the UI isolate
/// never decodes full 12-50 MP camera photos.
CalibrationWorkingImage? prepareCalibrationWorkingImage(
  Uint8List rawBytes, {
  int maxDimension = 1600,
}) {
  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) {
    return null;
  }
  var oriented = img.bakeOrientation(decoded);
  if (oriented.width <= 0 || oriented.height <= 0) {
    return null;
  }

  final longest = math.max(oriented.width, oriented.height);
  if (longest > maxDimension) {
    if (oriented.width >= oriented.height) {
      oriented = img.copyResize(
        oriented,
        width: maxDimension,
        interpolation: img.Interpolation.average,
      );
    } else {
      oriented = img.copyResize(
        oriented,
        height: maxDimension,
        interpolation: img.Interpolation.average,
      );
    }
  }

  final encoded = Uint8List.fromList(img.encodeJpg(oriented, quality: 92));
  return CalibrationWorkingImage(
    bytes: encoded,
    width: oriented.width,
    height: oriented.height,
  );
}

@immutable
class AvatarCalibrationParams {
  const AvatarCalibrationParams({
    required this.sourceBytes,
    required this.zoom,
    required this.panDx,
    required this.panDy,
    required this.viewportSize,
    required this.quarterTurns,
    this.outputSize = 768,
  });

  final Uint8List sourceBytes;
  final double zoom;
  final double panDx;
  final double panDy;
  final double viewportSize;
  final int quarterTurns;
  final int outputSize;
}

/// Crops and normalizes [params.sourceBytes] into a 1:1 square PNG matching
/// the user's interactive pan, zoom, and rotation selection.
Uint8List calibrateAvatarImageBytes(AvatarCalibrationParams params) {
  final decoded = img.decodeImage(params.sourceBytes);
  if (decoded == null) {
    return params.sourceBytes;
  }

  var oriented = img.bakeOrientation(decoded);
  final turns = ((params.quarterTurns % 4) + 4) % 4;
  if (turns != 0) {
    oriented = img.copyRotate(oriented, angle: turns * 90);
  }

  final rotW = oriented.width.toDouble();
  final rotH = oriented.height.toDouble();
  if (rotW <= 0 || rotH <= 0) {
    return params.sourceBytes;
  }

  final safeZoom = params.zoom.clamp(1.0, 5.0);
  final safeViewport = params.viewportSize > 0 ? params.viewportSize : 280.0;
  final baseScale = math.max(safeViewport / rotW, safeViewport / rotH);
  final totalScale = baseScale * safeZoom;

  final dispW = rotW * totalScale;
  final dispH = rotH * totalScale;
  final maxDx = math.max(0.0, (dispW - safeViewport) / 2.0);
  final maxDy = math.max(0.0, (dispH - safeViewport) / 2.0);
  final clampedDx = params.panDx.clamp(-maxDx, maxDx);
  final clampedDy = params.panDy.clamp(-maxDy, maxDy);

  final cropSideDouble = safeViewport / totalScale;
  final cropSide = cropSideDouble
      .round()
      .clamp(1, math.min(oriented.width, oriented.height))
      .toInt();

  final rawCropX = ((dispW - safeViewport) / 2.0 - clampedDx) / totalScale;
  final rawCropY = ((dispH - safeViewport) / 2.0 - clampedDy) / totalScale;

  final cropX = rawCropX.round().clamp(0, oriented.width - cropSide).toInt();
  final cropY = rawCropY.round().clamp(0, oriented.height - cropSide).toInt();

  final cropped = img.copyCrop(
    oriented,
    x: cropX,
    y: cropY,
    width: cropSide,
    height: cropSide,
  );
  final resized = img.copyResize(
    cropped,
    width: params.outputSize,
    height: params.outputSize,
    interpolation: img.Interpolation.average,
  );
  return Uint8List.fromList(img.encodePng(resized, level: 6));
}

class CallerAvatarCalibrationDialog extends StatefulWidget {
  const CallerAvatarCalibrationDialog({
    super.key,
    required this.imagePath,
    this.initialImageBytes,
    this.outputDirectoryOverride,
  });

  final String imagePath;
  final Uint8List? initialImageBytes;
  final Directory? outputDirectoryOverride;

  static Future<String?> show(
    BuildContext context, {
    required String imagePath,
    Uint8List? initialImageBytes,
    Directory? outputDirectoryOverride,
  }) {
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => CallerAvatarCalibrationDialog(
        imagePath: imagePath,
        initialImageBytes: initialImageBytes,
        outputDirectoryOverride: outputDirectoryOverride,
      ),
    );
  }

  @override
  State<CallerAvatarCalibrationDialog> createState() =>
      _CallerAvatarCalibrationDialogState();
}

class _CallerAvatarCalibrationDialogState
    extends State<CallerAvatarCalibrationDialog> {
  static const double _viewportSize = 260.0;

  Uint8List? _imageBytes;
  double _naturalWidth = 1.0;
  double _naturalHeight = 1.0;
  bool _isLoading = true;
  bool _isSaving = false;

  double _zoom = 1.0;
  double _baseZoomOnScaleStart = 1.0;
  Offset _panOffset = Offset.zero;
  Offset _lastFocalPoint = Offset.zero;
  int _quarterTurns = 0;

  @override
  void initState() {
    super.initState();
    final providedBytes = widget.initialImageBytes;
    if (providedBytes != null) {
      final prepared = prepareCalibrationWorkingImage(providedBytes);
      if (prepared != null) {
        _imageBytes = prepared.bytes;
        _naturalWidth = prepared.width.toDouble();
        _naturalHeight = prepared.height.toDouble();
        _isLoading = false;
        return;
      }
    }
    _loadSourceImage();
  }

  @override
  void dispose() {
    final bytes = _imageBytes;
    if (bytes != null) {
      MemoryImage(bytes).evict();
    }
    _imageBytes = null;
    super.dispose();
  }

  Future<void> _loadSourceImage() async {
    try {
      final file = File(widget.imagePath);
      if (!await file.exists()) {
        if (mounted) {
          Navigator.of(context).pop(widget.imagePath);
        }
        return;
      }
      final rawBytes = await file.readAsBytes();
      final prepared = await compute(prepareCalibrationWorkingImage, rawBytes);
      if (prepared == null) {
        if (mounted) {
          Navigator.of(context).pop(widget.imagePath);
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _imageBytes = prepared.bytes;
        _naturalWidth = prepared.width.toDouble();
        _naturalHeight = prepared.height.toDouble();
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(widget.imagePath);
      }
    }
  }

  double get _rotatedWidth =>
      (_quarterTurns % 2 == 0) ? _naturalWidth : _naturalHeight;

  double get _rotatedHeight =>
      (_quarterTurns % 2 == 0) ? _naturalHeight : _naturalWidth;

  Offset _clampOffset(Offset candidate, double zoom) {
    final rotW = _rotatedWidth;
    final rotH = _rotatedHeight;
    final baseScale = math.max(_viewportSize / rotW, _viewportSize / rotH);
    final totalScale = baseScale * zoom;
    final dispW = rotW * totalScale;
    final dispH = rotH * totalScale;
    final maxDx = math.max(0.0, (dispW - _viewportSize) / 2.0);
    final maxDy = math.max(0.0, (dispH - _viewportSize) / 2.0);
    return Offset(
      candidate.dx.clamp(-maxDx, maxDx),
      candidate.dy.clamp(-maxDy, maxDy),
    );
  }

  void _onScaleStart(ScaleStartDetails details) {
    _baseZoomOnScaleStart = _zoom;
    _lastFocalPoint = details.focalPoint;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    final nextZoom = (_baseZoomOnScaleStart * details.scale).clamp(1.0, 4.0);
    final delta = details.focalPoint - _lastFocalPoint;
    _lastFocalPoint = details.focalPoint;

    setState(() {
      _zoom = nextZoom;
      _panOffset = _clampOffset(_panOffset + delta, nextZoom);
    });
  }

  void _onZoomChanged(double value) {
    final nextZoom = value.clamp(1.0, 4.0);
    setState(() {
      _zoom = nextZoom;
      _panOffset = _clampOffset(_panOffset, nextZoom);
    });
  }

  void _rotateClockwise() {
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
      _panOffset = _clampOffset(_panOffset, _zoom);
    });
  }

  void _resetCalibration() {
    setState(() {
      _zoom = 1.0;
      _quarterTurns = 0;
      _panOffset = Offset.zero;
    });
  }

  Future<void> _applyCalibration() async {
    final sourceBytes = _imageBytes;
    if (sourceBytes == null || _isSaving) return;

    setState(() {
      _isSaving = true;
    });

    try {
      final params = AvatarCalibrationParams(
        sourceBytes: sourceBytes,
        zoom: _zoom,
        panDx: _panOffset.dx,
        panDy: _panOffset.dy,
        viewportSize: _viewportSize,
        quarterTurns: _quarterTurns,
      );
      final calibratedBytes = await compute(calibrateAvatarImageBytes, params);
      final baseDir = widget.outputDirectoryOverride ??
          await getApplicationSupportDirectory();
      final avatarDir = Directory(p.join(baseDir.path, 'call_avatars'));
      await avatarDir.create(recursive: true);
      final outputFile = File(
        p.join(
          avatarDir.path,
          'calibrated_${DateTime.now().millisecondsSinceEpoch}.png',
        ),
      );
      await outputFile.writeAsBytes(calibratedBytes, flush: true);
      if (mounted) {
        Navigator.of(context).pop(outputFile.path);
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(widget.imagePath);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final rotW = _rotatedWidth;
    final rotH = _rotatedHeight;
    final baseScale = math.max(_viewportSize / rotW, _viewportSize / rotH);
    final totalScale = baseScale * _zoom;
    final dispW = rotW * totalScale;
    final dispH = rotH * totalScale;
    final left = (_viewportSize - dispW) / 2.0 + _panOffset.dx;
    final top = (_viewportSize - dispH) / 2.0 + _panOffset.dy;

    return Dialog(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              trOrFallback('note.calibrateAvatarTitle', 'Resmi Kalibre Et'),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              trOrFallback(
                'note.calibrateAvatarHint',
                'Fotoğrafı daire içine hizalamak için sürükleyin ve yakınlaştırın',
              ),
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            if (_isLoading)
              const SizedBox(
                width: _viewportSize,
                height: _viewportSize,
                child: Center(child: CircularProgressIndicator()),
              )
            else
              GestureDetector(
                key: const Key('avatar_calibration_gesture_area'),
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                child: Container(
                  width: _viewportSize,
                  height: _viewportSize,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  clipBehavior: Clip.hardEdge,
                  child: Stack(
                    children: [
                      Positioned(
                        left: left,
                        top: top,
                        width: dispW,
                        height: dispH,
                        child: RotatedBox(
                          quarterTurns: _quarterTurns,
                          child: Image.memory(
                            _imageBytes!,
                            fit: BoxFit.fill,
                            filterQuality: FilterQuality.medium,
                            gaplessPlayback: true,
                          ),
                        ),
                      ),
                      IgnorePointer(
                        child: CustomPaint(
                          size: const Size(_viewportSize, _viewportSize),
                          painter: _CircularAvatarGuidePainter(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(Icons.zoom_out_rounded, size: 20),
                Expanded(
                  child: Slider(
                    key: const Key('avatar_calibration_zoom_slider'),
                    value: _zoom,
                    min: 1.0,
                    max: 4.0,
                    activeColor: Colors.pinkAccent,
                    onChanged: _isLoading || _isSaving ? null : _onZoomChanged,
                  ),
                ),
                const Icon(Icons.zoom_in_rounded, size: 20),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                TextButton.icon(
                  key: const Key('avatar_calibration_rotate_button'),
                  onPressed: _isLoading || _isSaving ? null : _rotateClockwise,
                  icon: const Icon(Icons.rotate_90_degrees_cw_rounded),
                  label: Text(trOrFallback('note.rotatePhoto', 'Döndür')),
                ),
                TextButton.icon(
                  key: const Key('avatar_calibration_reset_button'),
                  onPressed: _isLoading || _isSaving ? null : _resetCalibration,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: Text(trOrFallback('note.resetCalibration', 'Sıfırla')),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const Key('avatar_calibration_cancel_button'),
                    onPressed: _isSaving
                        ? null
                        : () => Navigator.of(context).pop(null),
                    child: Text(trOrFallback('app.cancel', 'İptal')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    key: const Key('avatar_calibration_apply_button'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.pinkAccent,
                      foregroundColor: Colors.white,
                    ),
                    onPressed:
                        _isLoading || _isSaving ? null : _applyCalibration,
                    child: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            trOrFallback('note.applyCalibration', 'Uygula'),
                          ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CircularAvatarGuidePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 4;

    final overlayPath = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCircle(center: center, radius: radius))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(
      overlayPath,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.52)
        ..style = PaintingStyle.fill,
    );

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.pinkAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
