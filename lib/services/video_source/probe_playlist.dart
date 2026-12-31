import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/utils/episode_url.dart';

/// Scoped to the matching entry in the open source sheet. Never store resolved
/// streams, cookies or request headers. The queue drops entries on handover.
class ProbePlaylist {
  ProbePlaylist(List<Road> roads, this.plugin, this.episode, this.line)
      : _rows = _copy(roads);

  final Object? plugin;
  final int episode;
  final int line;
  final List<Road> _rows;

  static List<Road> _copy(List<Road> roads) => [
    for (final row in roads)
      Road(name: row.name, data: List.of(row.data), identifier: List.of(row.identifier)),
  ];

  List<Road>? reuse(Object current, String base, String? page) {
    if (plugin == null || !identical(current, plugin) || page == null ||
        line < 0 || line >= _rows.length || episode < 1) return null;
    final urls = _rows[line].data;
    if (episode > urls.length || normalizeEpisodeUrl(base, urls[episode - 1]) != page) {
      return null;
    }
    return _copy(_rows);
  }
}

String episodeLabelKey(String text) {
  final s = text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  final n = RegExp(r'^(?:第|ep\.?)?0*([1-9]\d*)(?:集|话|話)?$').firstMatch(s);
  return n == null ? s : '#${n[1]}';
}

/// Prefer the tested line. Transfer a position only when the same episode
/// occurs exactly once on that line. Do not confuse specials with episode 1.
({int road, int episode})? matchEpisode(
  List<Road> roads, String label, {int? preferredRoad}
) {
  final key = episodeLabelKey(label);
  if (key.isEmpty) return null;
  for (final i in <int>{
    if (preferredRoad != null && preferredRoad >= 0 && preferredRoad < roads.length)
      preferredRoad,
    for (var i = 0; i < roads.length; i++) i,
  }) {
    final row = roads[i];
    final matches = [
      for (var j = 0; j < row.identifier.length; ++j)
        if (episodeLabelKey(row.identifier[j]) == key) j
    ];
    if (matches.length != 1) continue;
    final j = matches.single;
    if (j < row.data.length && row.data[j].trim().isNotEmpty) {
      return (road: i, episode: j + 1);
    }
  }
  return null;
}
