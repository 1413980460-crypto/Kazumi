import 'dart:async';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/player/resume_target.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart' show RuleCancelToken;
import 'package:kazumi/services/video_source/probe_playlist.dart';
import 'package:kazumi/services/video_source/source_probe.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/utils/episode_url.dart';

typedef ResumeSearch = Future<List<SearchItem>> Function(
    Plugin plugin, String keyword, RuleCancelToken token);
typedef ResumeProbe = ProbeTask Function(Plugin plugin, String src, String label,
    int offset, void Function(VideoSource) verified);
typedef ResumeStatus = ({int total, int searched, int testing, int starting});

Future<List<SearchItem>> _search(Plugin p, String keyword, RuleCancelToken token) async =>
    (await p.queryBangumi(keyword, cancelToken: token)).data;

ProbeTask _probe(Plugin p, String src, String label, int offset,
    void Function(VideoSource) verified) =>
    SourceProbe.forResult(p, src, episodeLabel: label, startAtSeconds: offset,
        firstRoadBudget: const Duration(seconds: 9), onVerified: verified);

/// Only invoked after the selected site failed. The first verified match
/// wins. Cancel pending searches AND resolvers, including on a network change.
class ResumeRecovery {
  ResumeRecovery({this.search = _search, this.probe = _probe,
    this.budget = const Duration(seconds: 22), SourceHealth? health})
      : health = health ?? sourceHealth;

  final ResumeSearch search;
  final ResumeProbe probe;
  final Duration budget;
  final SourceHealth health;

  Future<OnlineVideoPlaybackArgs?> find({
    required BangumiItem show,
    required String original,
    required String label,
    required int offset,
    required Iterable<Plugin> plugins,
    required RuleCancelToken cancel,
    required ProbeMode mode,
    required Object network,
    Set<String> previouslyPlayed = const {},
    void Function(ResumeStatus)? onProgress,
  }) async {
    final keyword = (show.nameCn.isEmpty ? show.name : show.nameCn).trim();
    if (!mode.automatic || cancel.isCancelled || keyword.isEmpty ||
        label.trim().isEmpty) {
      return null;
    }

    final seen = <String>{original};
    final ranked = plugins.where((p) => p.name.isNotEmpty && seen.add(p.name))
        .indexed.toList();
    double rank(String name) => health.resumeRank(name) -
        (previouslyPlayed.contains(name) ? .1 : 0);
    ranked.sort((a,b) {
      final cmp = rank(a.$2.name).compareTo(rank(b.$2.name));
      return cmp == 0 ? a.$1.compareTo(b.$1) : cmp;
    });
    // A concurrency limit is not a shortlist. Any installed rule can
    // replace one that failed, returned the wrong show or had no results.
    final sites = ranked.map((p) => p.$2).toList();
    if (sites.isEmpty) return null;

    final done = Completer<OnlineVideoPlaybackArgs?>();
    final tokens = <RuleCancelToken>{};
    final active = <ProbeTask>{};
    final starting = <ProbeTask>{};
    var next = 0;
    var searched = 0;
    bool stopped() => cancel.isCancelled || done.isCompleted;
    void publish() {
      if (stopped()) return;
      onProgress?.call((total: sites.length, searched: searched,
          testing: active.length, starting: starting.length));
    }
    void finish(OnlineVideoPlaybackArgs? value) {
      if (done.isCompleted) return;
      done.complete(cancel.isCancelled ? null : value);
      for (final token in tokens.toList()) {
        token.cancel();
      }
      for (final task in active.toList()) {
        task.cancel();
      }
    }

    Future<void> trySite(Plugin plugin) async {
      final token = RuleCancelToken();
      tokens.add(token);
      ProbeTask? task;
      var counted = false;
      try {
        final results = await search(plugin, keyword, token)
            .timeout(const Duration(seconds: 6));
        if (stopped()) return;
        searched++;
        counted = true;
        final item = exactShow(results, [show.nameCn, show.name]);
        if (item == null) return;
        VideoSource? media;
        task = probe(plugin, item.src, label, offset, (value) {
          if (!stopped()) media = value;
        });
        final current = task;
        active.add(current);
        publish();
        final result = await current.run((state) {
          if (stopped() || !active.contains(current)) return;
          if (state.phase == ProbePhase.starting) {
            starting.add(current);
          } else {
            starting.remove(current);
          }
          publish();
        });
        if (stopped()) return;
        health.record(plugin.name, result);
        final page = result.freshPage(DateTime.now());
        final rows = result.playlist?.reuse(plugin, plugin.baseUrl, page);
        if (page == null || rows == null || media == null) return;
        final episode = matchEpisode(rows, label, preferredRoad: result.road);
        if (episode == null || episode.road != result.road ||
            episode.episode != result.playlist!.episode ||
            normalizeEpisodeUrl(plugin.baseUrl,
                rows[episode.road].data[episode.episode - 1]) != page) {
          return;
        }
        finish(OnlineVideoPlaybackArgs(
          bangumiItem: show, plugin: plugin, title: item.name, src: item.src,
          roads: rows, testedPage: page,
          resume: (road: episode.road, episode: episode.episode, offset: offset),
          verifiedStart: VerifiedStart(plugin, page, media!, network: network),
        ));
      } catch (_) {
        // A failed search, CAPTCHA, or stale rule only rules out this candidate.
      } finally {
        if (!counted) searched++;
        if (task != null) {
          active.remove(task);
          starting.remove(task);
        }
        tokens.remove(token);
        if (!token.isCancelled) token.cancel();
        publish();
      }
    }

    Future<void> worker() async {
      while (!stopped() && next < sites.length) {
        await trySite(sites[next++]);
      }
    }

    final timer = Timer(budget, () => finish(null));
    publish();
    unawaited(cancel.whenCancel.then((_) => finish(null)));
    unawaited(Future.wait([
      for (var i = 0; i < mode.limit && i < sites.length; i++) worker(),
    ]).then((_) => finish(null)));
    final result = await done.future;
    timer.cancel();
    if (cancel.isCancelled) return null;
    KazumiLogger().i('Resume: original=$original checked=$next '
        'verified=${result?.plugin.name ?? "none"}');
    return result;
  }
}
