import 'package:flutter/foundation.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

/// The plugin already performs decoding through the platform asynchronously.
/// Calling a MethodChannel plugin inside `compute` can fail because that
/// spawned isolate does not own the registered plugin channel.
Future<Uint8List?> generateVideoThumbnailData(String videoPath) async {
  return VideoThumbnail.thumbnailData(
    video: videoPath,
    imageFormat: ImageFormat.JPEG,
    maxWidth: 128,
    quality: 75,
  );
}
