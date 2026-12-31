import 'package:kazumi/services/player/playback_startup.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/utils/episode_url.dart';

final _seriesNumber = RegExp(r'^第0*([1-9][0-9]*)(集|话)$');

String _label(String value) {
  final compact = value.replaceAll(RegExp(r'\s+'), '');
  final match = _seriesNumber.firstMatch(compact);
  return match == null ? compact : '第${match[1]}${match[2]}';
}

// The cyfz API and the site's episode tabs have different orders. Restrict
// this preference to known page URLs. Never reorder roads stored in history.
String? _cyfzId(String base, Road row, int index, int episode) {
  if (Uri.tryParse(base)?.host != 'www.cyfz.org' || row.data.length < episode) {
    return null;
  }
  final uri = Uri.tryParse(normalizeEpisodeUrl(base, row.data[episode - 1]));
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'www.cyfz.org' ||
      uri.port != 443 ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  final m = RegExp(
    r'^/vodplay/([0-9]+)-([0-9]+)-([0-9]+)\.html$',
  ).firstMatch(uri.path);
  if (m == null || m[2] != '$episode' || m[3] != '${index + 1}') return null;
  return m[1];
}

int initialOnlineRoad(
  List<Road> roads, {
  required String baseUrl,
  required int road,
  required int episode,
  required bool hasProgress,
  required bool documentStart,
  String? testedPage,
}) {
  // A fresh hint applies only to the exact first episode page, never an
  // index from a previous listing or a signed media URL from the resolver.
  if (testedPage != null && testedPage.isNotEmpty && road == 0 &&
      episode == 1 && !hasProgress) {
    final match = roads.indexWhere((r) => r.data.isNotEmpty &&
        normalizeEpisodeUrl(baseUrl, r.data.first) == testedPage);
    if (match >= 0) return match;
  }
  // Keep the API default with the legacy WebView parser.
  if (!documentStart ||
      road != 0 ||
      hasProgress ||
      roads.isEmpty ||
      episode < 1 ||
      roads.first.name != 'jsm3u8' ||
      _cyfzId(baseUrl, roads.first, 0, episode) == null) {
    return road;
  }
  return alternateRoad(
        roads,
        baseUrl: baseUrl,
        road: road,
        episode: episode,
        sitePreferenceOnly: true,
      ) ??
      road;
}

/// Both the list position and the label must identify the same episode.
/// A different translation, a duplicate label, or a reordered season is
/// ambiguous. Leave those choices to the viewer.
int? alternateRoad(
  List<Road> roads, {
  required String baseUrl,
  required int road,
  required int episode,
  bool sitePreferenceOnly = false,
  bool preferSiteOrder = true,
}) {
  if (road < 0 || road >= roads.length || episode < 1) return null;
  final index = episode - 1;
  bool containsEpisode(Road row) =>
      index < row.data.length &&
      index < row.identifier.length &&
      row.data[index].trim().isNotEmpty;
  bool unique(Road row, String title) =>
      row.identifier.where((s) => _label(s) == title).length == 1;
  final first = roads[road];
  if (!containsEpisode(first)) return null;
  final title = _label(first.identifier[index]);
  if (title.isEmpty || !unique(first, title)) return null;
  final original = episodeUrlKey(
    normalizeEpisodeUrl(baseUrl, first.data[index]),
  );
  final id = _cyfzId(baseUrl, first, road, episode);
  final preference = preferSiteOrder
      ? const ['cyfunB', 'cyfunC']
      : const ['jsm3u8'];
  final options = <int>{
    if (id != null)
      for (final name in preference)
        for (var i = 0; i < roads.length; i++)
          if (i != road && roads[i].name == name) i,
    if (!sitePreferenceOnly)
      for (var step = 1; step < roads.length; step++)
        (road + step) % roads.length,
  };
  for (final candidate in options) {
    final row = roads[candidate];
    if (id != null && _cyfzId(baseUrl, row, candidate, episode) != id) continue;
    if (!containsEpisode(row) ||
        _label(row.identifier[index]) != title ||
        !unique(row, title)) {
      continue;
    }
    final url = normalizeEpisodeUrl(baseUrl, row.data[index]);
    final uri = Uri.tryParse(url);
    if (uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        episodeUrlKey(url) != original) {
      return candidate;
    }
  }
  return null;
}

/// Resolve only the selected source. An opening failure or resolution
/// timeout permits one alternative,
/// while cancellation, other failures and a second timeout propagate.
Future<T> resolveWithRoadFallback<T>({
  required List<Road> roads,
  required String baseUrl,
  required int road,
  required int episode,
  bool preferSiteOrder = true,
  required bool Function() isActive,
  required Future<T> Function(int) resolve,
}) async {
  if (!isActive()) throw const VideoSourceCancelledException();
  try {
    return await resolve(road);
  } catch (error) {
    if (error is! VideoSourceTimeoutException &&
        error is! EpisodeHttpException &&
        error is! PlaybackOpenException) {
      rethrow;
    }
    if (!isActive()) throw const VideoSourceCancelledException();
    final next = alternateRoad(
      roads,
      baseUrl: baseUrl,
      road: road,
      episode: episode,
      preferSiteOrder: preferSiteOrder,
    );
    if (next == null) rethrow;
    return resolve(next);
  }
}
