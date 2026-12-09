import 'package:clock_analog/utils/note_web_link.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('normalizes HTTP(S), bare domains and legacy YouTube links', () {
    final examples = {
      '  HTTP://EXAMPLE.COM:8080/a?b=c#d  ': 'http://example.com:8080/a?b=c#d',
      'www.example.com': 'https://www.example.com',
      'example.com/docs': 'https://example.com/docs',
      'example.com:8443/path': 'https://example.com:8443/path',
      '//example.com/docs': 'https://example.com/docs',
      'youtu.be/dQw4w9WgXcQ': 'https://youtu.be/dQw4w9WgXcQ',
      'https://www.youtube.com/watch?v=dQw4w9WgXcQ':
          'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      'http://127.0.0.1:8080': 'http://127.0.0.1:8080',
      'http://[::1]:8080': 'http://[::1]:8080',
    };
    for (final entry in examples.entries) {
      expect(normalizeNoteWebLink(entry.key), Uri.parse(entry.value),
          reason: entry.key);
    }
  });

  test('rejects unsupported schemes, credentials and malformed links', () {
    for (final link in [
      '',
      'plain-text',
      'org.example://note/123',
      'not a link',
      'https://',
      'http:///example.com',
      'https://example.com:65536',
      'https://example.com:abc',
      'https://example.com..',
      'https://-example.com',
      'https://example.com/with space',
      r'https://example.com\path',
      'https://user@example.com',
      'javascript:alert(1)',
      'file:///example.com',
      'ftp://example.com',
      'notecaller://natural_note',
    ]) {
      expect(normalizeNoteWebLink(link), isNull, reason: link);
    }
  });

  test('opens normalized links in an external application', () async {
    MethodCall? launch;
    messenger.setMockMethodCallHandler(channel, (call) async {
      launch = call;
      return true;
    });

    expect(await openNoteWebLink('example.com/page'), isTrue);
    expect(launch?.method, 'launch');
    expect(launch?.arguments['url'], 'https://example.com/page');
    expect(launch?.arguments['useWebView'], isFalse);
    expect(launch?.arguments['useSafariVC'], isFalse);
  });

  test('invalid links never reach the launcher', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (_) async {
      calls++;
      return true;
    });

    expect(await openNoteWebLink('file:///example.com'), isFalse);
    expect(calls, 0);
  });

  test('reports a declined launch or platform error', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    expect(await openNoteWebLink('example.com'), isFalse);

    messenger.setMockMethodCallHandler(channel, (_) async {
      throw PlatformException(code: 'FAILED');
    });
    expect(await openNoteWebLink('example.com'), isFalse);
  });
}
