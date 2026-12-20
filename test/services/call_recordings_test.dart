import 'dart:async';

import 'package:clock_analog/services/call_recordings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('check and introduction finish before sequential playback', () async {
    final events = <String>[];
    final first = Completer<void>();
    final started = Completer<void>();
    final run = playCallRecordings(
      paths: ['missing', 'first', 'second'],
      active: () => true,
      exists: (path) async => path != 'missing',
      announceCheck: () async => events.add('check'),
      announcePlayback: () async => events.add('intro'),
      playToEnd: (path) async {
        events.add(path);
        if (path == 'first') {
          started.complete();
          await first.future;
        }
      },
    );
    await started.future;
    expect(events, ['check', 'intro', 'first']);
    first.complete();
    await run;
    expect(events, ['check', 'intro', 'first', 'second']);
  });

  test('no playable file means no playback announcement', () async {
    final events = <String>[];
    await playCallRecordings(
      paths: ['missing'],
      active: () => true,
      exists: (_) async => false,
      announceCheck: () async => events.add('check'),
      announcePlayback: () async => events.add('intro'),
      announceMissing: () async => events.add('missing'),
      playToEnd: (path) async => events.add(path),
    );
    expect(events, ['check', 'missing']);
  });

  test('ending the call during a clip prevents the next clip', () async {
    var active = true;
    final events = <String>[];
    await playCallRecordings(
      paths: ['first', 'second'],
      active: () => active,
      exists: (_) async => true,
      playToEnd: (path) async {
        events.add(path);
        active = false;
      },
    );
    expect(events, ['first']);
  });
}
