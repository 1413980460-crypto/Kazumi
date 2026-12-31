import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/services/player/resume_recovery.dart';
import 'package:kazumi/services/player/resume_target.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart' show RuleCancelToken;
import 'package:kazumi/services/video_source/probe_playlist.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';

final _show = BangumiItem(id: 42, type: 2, name: 'Show!', nameCn: '番剧！',
  summary: '', airDate: '', airWeekday: 4, rank: 0, images: const {},
  tags: const [], alias: const [], ratingScore: 0, votes: 0,
  votesCount: const [], info: '');
const _base = 'https://example.org/';
const _video = VideoSource(url: 'https://media.example.org/stream',
    offset: 0, type: VideoSourceType.online);

Plugin _plugin(String name) => Plugin.fromTemplate()..name = name..baseUrl = _base;
Road _row(List<String> labels, List<String> pages) =>
    Road(name: 'A', data: pages, identifier: labels);
History _item() => History(_show, 2, 'original', DateTime(2026), '/series', '第8集',
    episodePageUrl: '/old')..progresses[2] = Progress(2, 0, 147000);
final _matches = [SearchItem(name: '番 剧!', src: '/series')];

class _Task implements ProbeTask {
  _Task(this.start);
  final Future<ProbeState> Function() start;
  bool cancelled = false;
  @override
  Future<ProbeState> run(void Function(ProbeState) update) => start();
  @override
  void cancel() => cancelled = true;
}

ProbeState _ready(Plugin p, {String label = 'EP08', String page = '/good'}) =>
    ProbeState(ProbePhase.ready, road: 0, elapsed: const Duration(seconds: 1),
        finishedAt: DateTime.now(), page: 'https://example.org/good',
        playlist: ProbePlaylist([_row([label], [page])], p, 1, 0));

void main() {
  final rows = [
    _row(['第9集', '第7集', '第8集'], ['/9','/7','/line1']),
    _row(['EP08', '09'], ['/old','/line2']),
  ];

  test('switching and autoplay use the requested label, never its list index', () {
    expect(recoveryEpisodeLabel(rows, 0, 2), '第7集');
    expect(recoveryEpisodeLabel(rows, 1, 2), '09');
    expect(recoveryEpisodeLabel([_row([' SP08 '], ['/sp'])], 0, 1), 'SP08');
  });

  test('incomplete and ambiguous source lists do not start cross-site recovery', () {
    expect(recoveryEpisodeLabel(rows, -1, 1), isNull);
    expect(recoveryEpisodeLabel(rows, rows.length, 1), isNull);
    expect(recoveryEpisodeLabel(rows, 0, 0), isNull);
    expect(recoveryEpisodeLabel(rows, 0, 4), isNull);
    for (final row in [
      _row(['第8集', 'EP08'], ['/first', '/other']),
      _row(['  '], ['/empty']),
      _row([], ['/missing']),
      _row(['第8集'], []),
    ]) {
      expect(recoveryEpisodeLabel([row], 0, 1), isNull);
    }
  });

  test('episode 2 can move to another row and slot without the previous end time', () async {
    final original = _row(['第1集', '第02集'], ['/1', '/2']);
    final label = recoveryEpisodeLabel([original], 0, 2)!;
    final backup = _plugin('backup');
    final checked = <(String, int)>[];
    final recovery = ResumeRecovery(
      health: SourceHealth(),
      search: (plugin, keyword, cancel) async => _matches,
      probe: (plugin, src, requested, offset, verified) => _Task(() async {
        checked.add((requested, offset));
        verified(_video);
        return ProbeState(ProbePhase.ready, road: 1,
          finishedAt: DateTime.now(), elapsed: const Duration(milliseconds: 150),
          page: '${_base}two',
          playlist: ProbePlaylist([
            _row(['SP02', '第1集'], ['/special', '/one']),
            _row(['第3集', 'SP02', 'EP2'], ['/three', '/sp', '/two']),
          ], plugin, 3, 1),
        );
      }),
    );
    final result = await recovery.find(
      show: _show, original: 'original', label: label, offset: 0,
      plugins: [_plugin('original'), backup], cancel: RuleCancelToken(),
      mode: ProbeMode.batch, network: 'wifi',
    );
    expect(checked, [('第02集', 0)]);
    expect(result?.resume, (road: 1, episode: 3, offset: 0));
    expect(result?.verifiedStart?.take(backup, '${_base}two', 0, 'wifi')?.url, _video.url);
  });

  test('a cancelled episode ignores a late frame from a previously selected source', () async {
    final token = RuleCancelToken();
    final started = Completer<void>();
    final frame = Completer<ProbeState>();
    final backup = _plugin('late');
    late void Function(VideoSource) report;
    final task = _Task(() {
      started.complete();
      return frame.future;
    });
    final result = ResumeRecovery(
      health: SourceHealth(),
      search: (plugin, keyword, cancel) async => _matches,
      probe: (plugin, src, label, offset, verified) {
        report = verified;
        return task;
      },
    ).find(
      show: _show, original: 'original', label: '第2集', offset: 0,
      plugins: [backup], cancel: token, mode: ProbeMode.standard, network: 'wifi',
    );
    await started.future;
    token.cancel();
    expect(await result, isNull);
    expect(task.cancelled, isTrue);
    report(_video);
    frame.complete(_ready(backup, label: 'EP02'));
    await Future<void>.delayed(Duration.zero);
  });

  test('reordered roads restore the episode page and original position', () {
    expect(resumePoint(_item(), rows, baseUrl: _base, original: true),
        (road: 1, episode: 1, offset: 147));
  });

  test('probe for a later episode wins over history, never a different episode', () {
    expect(resumePoint(_item(), rows, baseUrl: _base, original: true,
        testedPage: 'https://example.org/line1'), (road: 0, episode: 3, offset: 147));
    expect(resumePoint(_item(), rows, baseUrl: _base, original: true,
        testedPage: 'https://example.org/7'), (road: 1, episode: 1, offset: 147));
  });

  test('new site maps by unique episode instead of index, with original seconds', () {
    expect(resumePoint(_item(), rows, baseUrl: _base, original: false),
        (road: 0, episode: 3, offset: 147));
    for (final row in [
      _row(['SP08'], ['/old']),
      _row(['8','08'], ['/1','/2']),
      _row(['8'], []),
    ]) {
      expect(resumePoint(_item(), [row], baseUrl: _base, original: false), isNull);
    }
  });

  test('strict show matching tolerates punctuation, refuses sequels and ties', () {
    expect(exactShow(_matches, ['番剧！']), same(_matches.first));
    expect(exactShow(_matches, ['番剧！ 第二季']), isNull);
    expect(exactShow([SearchItem(name: '番剧！ OVA', src: '/2')], ['番剧！']), isNull);
    expect(exactShow([..._matches, SearchItem(name:'番剧！', src:'/2')], ['番剧！']), isNull);
  });

  test('verified URL can only be consumed once for the exact page, rule and network', () {
    final p = _plugin('site');
    var now = DateTime(2026);
    VerifiedStart ticket() => VerifiedStart(p, '/8', _video, network: 'wifi', clock: () => now);
    final ok = ticket();
    expect(ok.take(p, '/8', 133, 'wifi')?.offset, 133);
    expect(ok.take(p, '/8', 0, 'wifi'), isNull);
    expect(ticket().take(p, '/9', 0, 'wifi'), isNull);
    expect(ticket().take(p, '/8', 0, 'mobile'), isNull);
    expect(ticket().take(_plugin('site'), '/8', 0, 'wifi'), isNull);
    final stale = ticket();
    now = now.add(const Duration(seconds: 30));
    expect(stale.take(p, '/8', 0, 'wifi'), isNull);
  });

  final sites = [_plugin('original'), _plugin('slow'), _plugin('works'),
      _plugin('other'), _plugin('fourth'), _plugin('fifth')];
  Future<OnlineVideoPlaybackArgs?> run(ResumeRecovery service, {RuleCancelToken? cancel,
      ProbeMode mode = ProbeMode.standard, List<Plugin>? plugins}) =>
      service.find(show: _show, original: 'original', label: '第8集', offset: 147,
        plugins: plugins ?? sites, cancel: cancel ?? RuleCancelToken(),
        mode: mode, network: 'wifi');

  test('manual mode and cancellation before the search issue no requests', () async {
    var queries = 0;
    final service = ResumeRecovery(search: (p, q, token) async {
      queries++;
      return [];
    });
    expect(await run(service, mode: ProbeMode.manual), isNull);
    expect(await run(service, cancel: RuleCancelToken()..cancel()), isNull);
    expect(queries, 0);
  });

  test('verified replacement keeps the progress and cancels the other resolver', () async {
    final queried = <String>[];
    final offsets = <int>[];
    final pending = Completer<ProbeState>();
    final slow = _Task(() => pending.future);
    final service = ResumeRecovery(health: SourceHealth(),
      search: (p, keyword, cancel) async {
        queried.add(p.name);
        return _matches;
      },
      probe: (p, src, label, offset, verified) {
        offsets.add(offset);
        return p.name == 'slow' ? slow : _Task(() async {
          verified(_video);
          return _ready(p);
        });
      });
    final args = (await run(service))!;
    expect(args.plugin.name, 'works');
    expect(args.resume, (road: 0, episode: 1, offset: 147));
    expect(queried, ['slow','works']);
    expect(offsets, [147, 147]);
    expect(slow.cancelled, isTrue);
    expect(args.verifiedStart!.take(args.plugin, args.testedPage!, 147, 'wifi')?.offset, 147);
    pending.complete(const ProbeState(ProbePhase.stopped));
  });

  test('no handoff for a failed frame, wrong label, stale playlist or wrong title', () async {
    var attempted = 0;
    final service = ResumeRecovery(health: SourceHealth(),
      search: (p, keyword, cancel) async => p.name == 'fourth'
          ? [SearchItem(name: '番剧！第二季', src: '/2')] : _matches,
      probe: (p, src, label, offset, verified) => _Task(() async {
        attempted++;
        if (p.name == 'slow') return const ProbeState(ProbePhase.failed);
        verified(_video);
        return p.name == 'works' ? _ready(p, label: 'SP08') : _ready(p, page: '/stale');
      }));
    expect(await run(service, mode: ProbeMode.batch), isNull);
    expect(attempted, 4);
  });

  test('cancel during search stops in-flight work and ignores late results', () async {
    final pending = Completer<List<SearchItem>>();
    final cancel = RuleCancelToken();
    final tokens = <RuleCancelToken>[];
    var probes = 0;
    final result = run(ResumeRecovery(
      search: (p, keyword, token) {
        tokens.add(token);
        return pending.future;
      }, probe: (p, src, label, offset, verified) {
        probes++;
        return _Task(() async => _ready(p));
      }), cancel: cancel);
    cancel.cancel();
    expect(await result, isNull);
    expect(tokens, hasLength(2));
    expect(tokens.every((t) => t.isCancelled), isTrue);
    pending.complete(_matches);
    await Future<void>.delayed(Duration.zero);
    expect(probes, 0);
  });

  test('deadline also stops a blocked resolver', () async {
    final pending = Completer<ProbeState>();
    final slow = _Task(() => pending.future);
    final service = ResumeRecovery(budget: const Duration(milliseconds: 25),
      search: (p, keyword, token) async => _matches,
      probe: (p, src, label, offset, verified) => slow);
    expect(await run(service, plugins: [sites[1]]), isNull);
    expect(slow.cancelled, isTrue);
    pending.complete(const ProbeState(ProbePhase.stopped));
  });

  test('healthy sources first without suppressing later rules or retrying the original', () async {
    final queried = <String>[];
    final health = SourceHealth()..record('fifth',_ready(sites.last))
        ..record('slow', const ProbeState(ProbePhase.failed));
    await run(ResumeRecovery(health: health, search: (p, q, token) async {
      queried.add(p.name);
      return [];
    }), plugins: [...sites, sites.last]);
    expect(queried, ['fifth','works','other','fourth','slow']);
  });

  for (final mode in [ProbeMode.standard, ProbeMode.batch]) {
    test('a verified match beyond the first batch wins in ${mode.name} mode', () async {
      final queue = [for (var i = 0; i < 11; i++) _plugin('slow$i'), _plugin('AGE')];
      final status = <ResumeStatus>[];
      var running = 0;
      var peak = 0;
      final result = await ResumeRecovery(health: SourceHealth(),
        search: (p, q, token) async {
          running++;
          if (peak < running) peak = running;
          await Future<void>.delayed(const Duration(milliseconds: 1));
          running--;
          return p.name == 'AGE' ? _matches : <SearchItem>[];
        },
        probe: (p, src, label, offset, verified) => _Task(() async {
          verified(_video);
          return _ready(p);
        }),
      ).find(show: _show, original: 'cyfz', label: '第8集', offset: 147,
          plugins: queue, cancel: RuleCancelToken(), mode: mode, network: 'wifi',
          onProgress: status.add);
      expect(peak, mode.limit);
      expect(result?.plugin.name, 'AGE');
      expect(result?.resume?.offset, 147);
      expect(status.last.total, 12);
      expect(status.last.searched, 12);
      expect(status.last.testing, 1);
    });
  }
}
