import 'dart:async';
import 'package:kazumi/services/video_source/probe_playlist.dart';

import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/webview_feature_service.dart';
import 'package:kazumi/services/player/playback_startup.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/video_source/road_fallback.dart';
import 'package:kazumi/services/video_source/source_probe_player.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/services/video_source/webview_video_source_service.dart';
import 'package:kazumi/utils/episode_url.dart';

final class SourceProbe implements ProbeTask {
  SourceProbe(
    this.name,
    this.baseUrl,
    this._playlist,
    this._resolver,
    this._firstFrame,
    this._modern, {
    this.owner,
    this.onVerified,
    this.firstRoadBudget,
    this.episodeLabel,
    this.useLegacyParser = false,
    this.budget = const Duration(seconds: 55),
  });

  factory SourceProbe.forResult(
    Plugin p,
    String src, {
    String? episodeLabel,
    int startAtSeconds = 0,
    Duration? firstRoadBudget,
    void Function(VideoSource)? onVerified,
  }) => SourceProbe(
    p.name,
    p.baseUrl,
    (token) => p.queryChapterRoads(src, cancelToken: token),
    WebViewVideoSourceService(),
    (source, token) => probeFirstFrame(p, source, token, startAtSeconds: startAtSeconds),
    WebViewFeatureService.isDocumentStartScriptSupported,
    owner: p,
    onVerified: onVerified,
    firstRoadBudget: firstRoadBudget,
    episodeLabel: episodeLabel,
    useLegacyParser: p.useLegacyParser,
  );

  final Object? owner;
  // Only the inline resume operation may hand its tested stream directly
  // to the foreground player. ProbeState and history never store the URL.
  final void Function(VideoSource)? onVerified;
  final String? episodeLabel;
  final String name;
  final String baseUrl;
  final Future<List<Road>> Function(RuleCancelToken) _playlist;
  final IVideoSourceService _resolver;
  final Future<Duration> Function(VideoSource, RuleCancelToken) _firstFrame;
  final bool _modern;
  final Duration budget;
  final Duration? firstRoadBudget;
  final bool useLegacyParser;
  final _token = RuleCancelToken();

  @override
  void cancel() {
    if (!_token.isCancelled) _token.cancel();
    _resolver.cancel();
  }

  void _check() {
    if (_token.isCancelled) throw const VideoSourceCancelledException();
  }

  @override
  Future<ProbeState> run(void Function(ProbeState) update) async {
    final clock = Stopwatch()..start();
    var phase = ProbePhase.playlist;
    int? road, previous;
    ProbeState state(
      ProbePhase next, {
      String? problem,
      String? page,
      ProbePlaylist? playlist,
      Duration? measured,
    }) => ProbeState(
      next,
      road: road,
      previous: previous,
      problem: problem,
      page: page,
      playlist: playlist,
      elapsed: measured ?? (next == ProbePhase.failed ? clock.elapsed : null),
      finishedAt: next == ProbePhase.ready ? DateTime.now() : null,
    );
    Future<ProbeState> measure() async {
      _check();
      final roads = await _playlist(
        _token,
      ).timeout(const Duration(seconds: 15));
      _check();
      if (roads.isEmpty || (episodeLabel == null && roads.first.data.isEmpty)) {
        throw ChapterErrorException(name);
      }
      final match = episodeLabel == null ? null : matchEpisode(roads, episodeLabel!);
      if (episodeLabel != null && match == null) {
        return state(ProbePhase.failed, problem: '未匹配本集');
      }
      final episode = match?.episode ?? 1;
      final initial = initialOnlineRoad(
        roads,
        baseUrl: baseUrl,
        road: match?.road ?? 0,
        episode: episode,
        hasProgress: false,
        documentStart: _modern,
      );
      final reserveAlternate = firstRoadBudget != null &&
          alternateRoad(roads, baseUrl: baseUrl, road: initial, episode: episode,
              preferSiteOrder: _modern) != null;
      return resolveWithRoadFallback<ProbeState>(
        roads: roads,
        baseUrl: baseUrl,
        road: initial,
        episode: episode,
        preferSiteOrder: _modern,
        isActive: () => !_token.isCancelled,
        resolve: (index) async {
          _check();
          previous = road;
          road = index;
          update(state(phase = ProbePhase.resolving));
          final page = normalizeEpisodeUrl(baseUrl, roads[index].data[episode - 1]);
          if (!_webUrl(page)) throw const VideoSourceNotFoundException();
          final firstLimit = reserveAlternate && index == initial ? firstRoadBudget : null;
          final attempt = Stopwatch()..start();
          final media = await _resolver.resolve(
            page,
            useLegacyParser: useLegacyParser,
            timeout: firstLimit ?? const Duration(seconds: 15),
          );
          _check();
          if (!_webUrl(media.url)) throw const VideoSourceNotFoundException();
          update(state(phase = ProbePhase.starting));
          final beforeOpen = clock.elapsed;
          final toFrame = firstLimit == null
              ? await _firstFrame(media, _token)
              : await _firstFrameWithin(media, firstLimit - attempt.elapsed);
          _check();
          onVerified?.call(media);
          return state(
            ProbePhase.ready,
            page: page,
            measured: beforeOpen + toFrame,
            playlist: ProbePlaylist(roads, owner, episode, index),
          );
        },
      );
    }

    ProbeState result;
    try {
      result = await Future.any([
        measure(),
        _token.whenCancel.then((_) => const ProbeState(ProbePhase.stopped)),
      ]).timeout(budget);
    } catch (e) {
      result = _token.isCancelled
          ? const ProbeState(ProbePhase.stopped)
          : state(ProbePhase.failed, problem: _problem(e, phase));
    } finally {
      cancel();
      try {
        await _resolver.dispose().timeout(const Duration(seconds: 2));
      } catch (_) {
        KazumiLogger().w('SourceProbe: cleanup delayed');
      }
    }
    KazumiLogger().i('SourceProbe: $name ${result.phase.name} ${result.label}');
    return result;
  }

  /// End only this line's muted player when its time runs out. The shared
  /// probe token must remain usable for the next matching line.
  Future<Duration> _firstFrameWithin(VideoSource media, Duration remaining) async {
    if (remaining <= Duration.zero) {
      throw const PlaybackOpenException(timedOut: true);
    }
    final line = RuleCancelToken();
    unawaited(_token.whenCancel.then((_) {
      if (!line.isCancelled) line.cancel();
    }));
    try {
      return await _firstFrame(media, line).timeout(remaining, onTimeout: () {
        throw const PlaybackOpenException(timedOut: true);
      });
    } finally {
      if (!line.isCancelled) line.cancel();
    }
  }
}

bool _webUrl(String value) {
  final uri = Uri.tryParse(value);
  return uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty &&
      uri.userInfo.isEmpty;
}

String _problem(Object error, ProbePhase phase) {
  final cause = error is ChapterErrorException ? error.cause : error;
  final stage = switch (phase) {
    ProbePhase.playlist => '列表',
    ProbePhase.resolving => '解析',
    _ => '首帧',
  };
  return switch (cause) {
    EpisodeHttpException(:final status, :final media) =>
      '${media ? '视频' : '播放页'} HTTP $status',
    NetworkException(statusCode: final int code) => '$stage HTTP $code',
    NetworkException(
      type: NetworkExceptionType.connectionTimeout ||
          NetworkExceptionType.receiveTimeout ||
          NetworkExceptionType.sendTimeout,
    ) ||
    VideoSourceTimeoutException() ||
    TimeoutException() ||
    PlaybackOpenException(timedOut: true) => '$stage超时',
    CaptchaRequiredException() => '需要验证',
    PlaybackOpenException() => '起播失败',
    null => '无播放线路',
    _ => '$stage失败',
  };
}
