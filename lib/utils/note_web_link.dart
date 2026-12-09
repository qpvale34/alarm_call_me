import 'package:url_launcher/url_launcher.dart';

final _webScheme = RegExp(r'^https?://', caseSensitive: false);
final _explicitScheme = RegExp(r'^[a-z][a-z0-9+.\-]*://', caseSensitive: false);
final _invalidLinkCharacters = RegExp(r'[\s\\\x00-\x1f\x7f]');
final _domainLabel = RegExp(
  r'^[\p{L}\p{N}](?:[\p{L}\p{M}\p{N}-]{0,61}[\p{L}\p{M}\p{N}])?$',
  unicode: true,
);

/// Normalizes saved and newly entered HTTP(S) links. Bare domains use HTTPS.
Uri? normalizeNoteWebLink(String raw) {
  final link = raw.trim();
  if (link.isEmpty || _invalidLinkCharacters.hasMatch(link)) return null;

  final hasWebScheme = _webScheme.hasMatch(link);
  if (!hasWebScheme && _explicitScheme.hasMatch(link)) return null;
  final uri = Uri.tryParse(
    hasWebScheme
        ? link
        : '${link.startsWith('//') ? 'https:' : 'https://'}$link',
  );
  if (uri == null ||
      uri.host.isEmpty ||
      uri.authority.contains('@') ||
      uri.port > 65535) {
    return null;
  }

  // Uri validates IPv6 addresses when parsing a bracketed host.
  if (uri.host.contains(':')) return uri;

  try {
    final host = Uri.decodeComponent(uri.host);
    final domain =
        host.endsWith('.') ? host.substring(0, host.length - 1) : host;
    final labels = domain.split('.');
    if ((!hasWebScheme && labels.length < 2) ||
        !labels.every(_domainLabel.hasMatch)) {
      return null;
    }
    return uri;
  } on FormatException {
    return null;
  } on ArgumentError {
    return null;
  }
}

/// Launches a valid note link externally and reports whether it opened.
Future<bool> openNoteWebLink(String raw) async {
  final uri = normalizeNoteWebLink(raw);
  if (uri == null) return false;

  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
