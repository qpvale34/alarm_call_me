import 'package:flutter/foundation.dart';

enum DeepLinkRouteType {
  createNote,
  call,
  openNote,
  openApp,
  naturalNote,
  quickVoice,
  premium,
  invalid,
}

@immutable
class DeepLinkRoute {
  const DeepLinkRoute._({
    required this.type,
    required this.uri,
    this.initialAction,
    this.noteId,
    this.reason,
  });

  final DeepLinkRouteType type;
  final Uri uri;
  final String? initialAction;
  final String? noteId;
  final String? reason;

  String? get naturalNoteText => type == DeepLinkRouteType.naturalNote
      ? uri.queryParameters['text']
      : null;

  List<String> get naturalNoteImageTokens =>
      type == DeepLinkRouteType.naturalNote
          ? uri.queryParametersAll['image'] ?? const <String>[]
          : const <String>[];

  static DeepLinkRoute parse(Uri uri) {
    if (uri.scheme != 'notecaller') {
      return DeepLinkRoute._(
        type: DeepLinkRouteType.invalid,
        uri: uri,
        reason: 'Invalid deep link scheme: ${uri.scheme}',
      );
    }

    switch (uri.host) {
      case 'create_note':
        final initialAction =
            uri.pathSegments.isNotEmpty ? uri.pathSegments.first : null;
        return DeepLinkRoute._(
          type: DeepLinkRouteType.createNote,
          uri: uri,
          initialAction: initialAction,
        );
      case 'call':
        return DeepLinkRoute._(
          type: DeepLinkRouteType.call,
          uri: uri,
        );
      case 'note':
        if (uri.pathSegments.isEmpty || uri.pathSegments.last.trim().isEmpty) {
          return DeepLinkRoute._(
            type: DeepLinkRouteType.invalid,
            uri: uri,
            reason: 'Missing note ID in deep link',
          );
        }
        return DeepLinkRoute._(
          type: DeepLinkRouteType.openNote,
          uri: uri,
          noteId: uri.pathSegments.last,
        );
      case 'open_app':
        return DeepLinkRoute._(
          type: DeepLinkRouteType.openApp,
          uri: uri,
        );
      case 'premium':
        return DeepLinkRoute._(
          type: DeepLinkRouteType.premium,
          uri: uri,
        );
      case 'quick_voice':
        return DeepLinkRoute._(type: DeepLinkRouteType.quickVoice, uri: uri);
      case 'natural_note':
        return DeepLinkRoute._(
          type: DeepLinkRouteType.naturalNote,
          uri: uri,
        );
      default:
        return DeepLinkRoute._(
          type: DeepLinkRouteType.invalid,
          uri: uri,
          reason: 'Unknown deep link host: ${uri.host}',
        );
    }
  }
}
