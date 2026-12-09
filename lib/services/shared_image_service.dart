import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Resolves native share tokens only inside the app-managed shared image folder.
class SharedImageService {
  const SharedImageService({this.applicationSupportDirectoryProvider});

  final Future<Directory> Function()? applicationSupportDirectoryProvider;

  static final _basenamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]*$');

  Future<List<String>> resolveTokens(Iterable<String> tokens) async {
    final tokenList = tokens.toList(growable: false);
    if (tokenList.isEmpty) return const <String>[];
    final support = await (applicationSupportDirectoryProvider?.call() ??
        getApplicationSupportDirectory());
    final directory =
        Directory('${support.path}${Platform.pathSeparator}shared_images');
    final resolved = <String>[];
    final seen = <String>{};
    for (final token in tokenList) {
      if (token.length > 255 ||
          !_basenamePattern.hasMatch(token) ||
          token == '.' ||
          token == '..') {
        continue;
      }
      if (!seen.add(token)) continue;
      final file = File('${directory.path}${Platform.pathSeparator}$token');
      try {
        if (await file.exists()) resolved.add(file.path);
      } on FileSystemException {
        // A single inaccessible share should not block the remaining images.
      }
    }
    return resolved;
  }
}
