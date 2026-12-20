/// Wait for each spoken prompt and each recording to finish before advancing.
Future<void> playCallRecordings({
  required List<String> paths,
  required bool Function() active,
  required Future<bool> Function(String path) exists,
  required Future<void> Function(String path) playToEnd,
  Future<void> Function()? announceCheck,
  Future<void> Function()? announcePlayback,
  Future<void> Function()? announceMissing,
}) async {
  if (!active()) return;
  if (announceCheck != null) await announceCheck();
  var announced = false;
  for (final path in paths) {
    if (!active()) return;
    if (path.trim().isEmpty || !await exists(path)) continue;
    if (!active()) return;
    if (!announced && announcePlayback != null) {
      await announcePlayback();
      announced = true;
    }
    if (!active()) return;
    await playToEnd(path);
  }
  if (!announced && active() && announceMissing != null) {
    await announceMissing();
  }
}
