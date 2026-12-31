import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/services/video_source/probe_playlist.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/utils/episode_url.dart';

typedef ResumePoint = ({int road, int episode, int offset});

/// Capture the requested episode before a line change can alter the selection.
/// A playlist index alone cannot identify the same episode on another site.
String? recoveryEpisodeLabel(List<Road> roads, int road, int episode) {
  if (road < 0 || road >= roads.length || episode < 1) return null;
  final row = roads[road];
  if (episode > row.identifier.length || episode > row.data.length) return null;
  final label = row.identifier[episode - 1].trim();
  final key = episodeLabelKey(label);
  if (key.isEmpty) return null;
  for (var i = 0; i < row.identifier.length; i++) {
    if (i != episode - 1 && episodeLabelKey(row.identifier[i]) == key) {
      return null;
    }
  }
  return label;
}

String historyLabel(History item) {
  final label = item.lastWatchEpisodeName.trim();
  if (label.isNotEmpty) return label;
  return item.lastWatchEpisode > 0 ? '第${item.lastWatchEpisode}集' : '';
}

int historySeconds(History item) {
  final seconds = item.progresses[item.lastWatchEpisode]?.progress.inSeconds ?? 0;
  return seconds > 0 ? seconds : 0;
}

// Whitespace and typographic punctuation vary by source. Never discard season
// numbers, brackets, suffixes, OVA/SP markers or the rest of the title.
String _titleKey(String s) => s.toLowerCase().replaceAll(RegExp(r'\s+'), '')
    .replaceAll('！','!').replaceAll('？','?').replaceAll('：',':');

SearchItem? exactShow(Iterable<SearchItem> results, Iterable<String> titles) {
  final names = titles.map(_titleKey).where((s) => s.isNotEmpty).toSet();
  final unique = <String, SearchItem>{};
  for (final item in results) {
    if (item.src.trim().isNotEmpty && names.contains(_titleKey(item.name))) {
      unique[item.src] = item;
    }
  }
  return unique.length == 1 ? unique.values.single : null;
}

/// A measured page outranks a stored row index. Within the original plugin
/// the saved episode page is a stable identifier even after rows are sorted.
ResumePoint? resumePoint(History item, List<Road> roads, {
  required String baseUrl,
  required bool original,
  String? testedPage,
}) {
  if (item.lastWatchEpisode < 1 || roads.isEmpty) return null;
  final label = historyLabel(item);
  final seconds = historySeconds(item);
  final previous = original ? item.progresses[item.lastWatchEpisode]?.road : null;
  ResumePoint? forPage(String? page, {required bool measured}) {
    if (page == null || page.trim().isEmpty) return null;
    final key = episodeUrlKey(normalizeEpisodeUrl(baseUrl, page));
    for (var i = 0; i < roads.length; i++) {
      final row = roads[i];
      for (var j = 0; j < row.data.length && j < row.identifier.length; j++) {
        if (row.data[j].trim().isEmpty ||
            episodeUrlKey(normalizeEpisodeUrl(baseUrl, row.data[j])) != key) {
          continue;
        }
        if ((measured || item.lastWatchEpisodeName.trim().isNotEmpty) &&
            episodeLabelKey(row.identifier[j]) != episodeLabelKey(label)) {
          continue;
        }
        return (road: i, episode: j + 1, offset: seconds);
      }
    }
    return null;
  }

  final page = forPage(testedPage, measured: true) ??
      (original ? forPage(item.episodePageUrl, measured: false) : null);
  if (page != null) return page;
  final target = matchEpisode(roads, label, preferredRoad: previous);
  if (target == null) return null;
  return (road: target.road, episode: target.episode, offset: seconds);
}

/// Opaque, single-use handoff. Do not retain a signed stream in history,
/// analytics, source health, or the route after the initial open.
final class VerifiedStart {
  VerifiedStart(this.plugin, this.page, VideoSource source,
      {required this.network, DateTime Function()? clock})
      : _source = source, _now = clock ?? DateTime.now {
    _created = _now();
  }

  final Object plugin;
  final String page;
  final Object network;
  final DateTime Function() _now;
  late final DateTime _created;
  VideoSource? _source;

  VideoSource? take(Object current, String url, int offset, Object transport) {
    final source = _source;
    _source = null;
    final age = _now().difference(_created);
    if (source == null || !identical(current, plugin) || url != page ||
        transport != network || age.isNegative || age >= const Duration(seconds: 30)) {
      return null;
    }
    return VideoSource(url: source.url, type: source.type, format: source.format,
        offset: offset);
  }
}
