import 'dart:io';

import 'package:clock_analog/services/shared_image_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('shared-image-service-');
  });

  tearDown(() async {
    await temp.delete(recursive: true);
  });

  test('resolves only managed basenames, deduplicates, skips bad files',
      () async {
    final managed =
        Directory('${temp.path}${Platform.pathSeparator}shared_images');
    await managed.create();
    final first = File('${managed.path}${Platform.pathSeparator}one.jpg');
    final second = File('${managed.path}${Platform.pathSeparator}two.png');
    await first.writeAsBytes([1]);
    await second.writeAsBytes([2]);
    final paths = await SharedImageService(
      applicationSupportDirectoryProvider: () async => temp,
    ).resolveTokens([
      'one.jpg',
      '../one.jpg',
      'two.png',
      'one.jpg',
      '${'x' * 256}.jpg',
      'missing.jpg',
    ]);

    expect(paths, [first.path, second.path]);
  });

  test('empty token list does not ask path provider for a directory', () async {
    var calls = 0;

    expect(
      await SharedImageService(
        applicationSupportDirectoryProvider: () async {
          calls++;
          return temp;
        },
      ).resolveTokens([]),
      isEmpty,
    );
    expect(calls, 0);
  });
}
