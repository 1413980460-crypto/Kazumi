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
