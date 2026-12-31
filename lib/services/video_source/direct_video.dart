import 'video_source_format.dart';

/// Only explicit HTTP media paths. Never match a suffix inside a page query.
VideoSourceFormat? directVideoFormat(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final path = uri.path.toLowerCase();
  if (path.endsWith('.m3u8')) return VideoSourceFormat.hls;
  if (path.endsWith('.mp4') || path.endsWith('.webm')) {
    return VideoSourceFormat.auto;
  }
  return null;
}

/// Fallback for a GET issued by an embedded video player. Leave POST playlists
/// to the existing response parser, which preserves the response body.
VideoSourceFormat? androidMediaRequest(
  String url,
  String? method,
  Map<String, String>? headers,
) {
  if (method?.toUpperCase() != 'GET') return null;
  final lower = url.toLowerCase();
  if ([
    'googleads',
    'googlesyndication',
    'adtrafficquality',
    'doubleclick',
  ].any(lower.contains)) {
    return null;
  }
  final format = directVideoFormat(url);
  if (format == VideoSourceFormat.auto) {
    final range = headers?['Range'] ?? headers?['range'];
    if (range == null || !range.startsWith('bytes=')) return null;
  }
  return format;
}
