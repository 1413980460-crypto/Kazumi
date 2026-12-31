import 'dart:async';
import 'package:kazumi/services/video_source/next_episode_hint.dart';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/settings/source_probe_settings.dart';
import 'package:kazumi/services/storage/settings_keys.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart' show RuleCancelToken;
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/services/player/playback_startup.dart';
import 'package:kazumi/services/video_source/road_fallback.dart';
import 'package:kazumi/services/video_source/source_probe.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';

class _Task implements ProbeTask {
  final done = Completer<ProbeState>();
  bool cancelled = false;
  @override
  void cancel() => cancelled = true;
  @override
  Future<ProbeState> run(void Function(ProbeState) update) => done.future;
}

class _Resolver implements IVideoSourceService {
  final urls = <String>[];
  bool disposed = false;
  bool cancelled = false;
  Object? error;
  @override
  Future<VideoSource> resolve(
    String episodeUrl, {
    required bool useLegacyParser,
    int offset = 0,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    urls.add(episodeUrl);
    if (error != null) throw error!;
    return VideoSource(
      url: '$episodeUrl/stream.m3u8?token=example',
      offset: 0,
      type: VideoSourceType.online,
    );
  }

  @override
  void cancel() => cancelled = true;
  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

void main() {
  const a = (name: 'a', keyword: 'one', src: '1');
  const b = (name: 'b', keyword: 'one', src: '2');
  const c = (name: 'c', keyword: 'one', src: '3');
  const ok = ProbeState(ProbePhase.ready);
  Future<void> next() => Future<void>.delayed(Duration.zero);
  group('saved probe preferences', () {
    test('Wi-Fi defaults to eight and mobile never opts in by default', () {
      final wifi = SettingsKeys.wifiSourceProbeMode;
      final mobile = SettingsKeys.mobileSourceProbeMode;
      expect(wifi.name, isNot(mobile.name));
      expect(
        SettingsKeys.byGroup(SettingGroup.player),
        containsAll([wifi, mobile]),
      );
      expect(ProbeMode.stored(wifi.defaultValue), ProbeMode.batch);
      expect(ProbeMode.stored(mobile.defaultValue), ProbeMode.manual);
      expect(
        ProbeMode.stored('unknown', fallback: ProbeMode.manual),
        ProbeMode.manual,
      );
    });
    test('both choices are independent, even across a handover', () {
      for (final wifi in ProbeMode.values) {
        for (final mobile in ProbeMode.values) {
          final prefs = SourceProbePreferences(wifi: wifi, mobile: mobile);
          expect(prefs.forNetwork(NetworkTransport.wifi), wifi);
          expect(prefs.forNetwork(NetworkTransport.mobile), mobile);
          expect(prefs.forNetwork(NetworkTransport.other), ProbeMode.manual);
          expect(prefs.forNetwork(NetworkTransport.offline), ProbeMode.manual);
        }
      }
    });
    test(
      'mobile opt-in starts eight probes without a tap on a new sheet',
      () async {
        const prefs = SourceProbePreferences(
          wifi: ProbeMode.manual,
          mobile: ProbeMode.batch,
        );
        final calls = <ProbeTarget>[];
        final queue = SourceProbeQueue(
          (key) {
            calls.add(key);
            return _Task();
          },
          () {},
          mode: prefs.forNetwork(NetworkTransport.mobile),
        );
        queue.sync(
          List.generate(10, (i) => (name: 's$i', keyword: 'a', src: '$i')),
        );
        await next();
        expect(calls, hasLength(8));
        expect(queue.queued, 2);
        queue.changeNetwork(prefs.forNetwork(NetworkTransport.wifi));
        expect(queue.busy, isFalse);
        queue.dispose();
      },
    );
  });
  group('network-aware first frame probes', () {
    final targets = List.generate(
      11,
      (i) => (name: 's$i', keyword: 'x', src: '$i'),
    );
    late List<_Task> jobs;
    late List<ProbeTarget> started;
    late SourceProbeQueue queue;
    setUp(() {
      jobs = [];
      started = [];
      queue = SourceProbeQueue(
        (key) {
          started.add(key);
          jobs.add(_Task());
          return jobs.last;
        },
        () {},
        mode: ProbeMode.manual,
      );
    });
    tearDown(() => queue.dispose());

    test('only an unambiguous Wi-Fi transport enables Wi-Fi preferences', () {
      const wifi = ConnectivityResult.wifi;
      const cell = ConnectivityResult.mobile;
      expect(NetworkTransport.fromResults([wifi]), NetworkTransport.wifi);
      expect(
        NetworkTransport.fromResults([cell, wifi]),
        NetworkTransport.mobile,
      );
      expect(NetworkTransport.fromResults([cell]), NetworkTransport.mobile);
      expect(
        NetworkTransport.fromResults([ConnectivityResult.none]),
        NetworkTransport.offline,
      );
      expect(
        NetworkTransport.fromResults([ConnectivityResult.vpn]),
        NetworkTransport.other,
      );
      expect(NetworkTransport.fromResults([]), NetworkTransport.other);
      for (final mode in ProbeMode.values) {
        expect(ProbeMode.stored(mode.name), mode);
      }
      expect(ProbeMode.stored('corrupt'), ProbeMode.standard);
    });

    test(
      'manual mode starts only a clicked source and ignores duplicates',
      () async {
        queue.sync([a, b, c]);
        await next();
        expect(jobs, isEmpty);
        expect(queue.busy, isFalse);
        expect(queue[a]?.phase, ProbePhase.idle);
        expect(queue.measured, 0);
        queue.startOne(b);
        queue.startOne(b);
        queue.sync([a, b, c, ...targets]);
        await next();
        expect(started, [b]);
        jobs.single.done.complete(ok);
        await next();
        expect(queue.ready, 1);
        expect(queue.busy, isFalse);
        queue.startOne(b);
        await next();
        expect(started, [b, b]);
      },
    );

    test('one mobile batch covers only already listed sources', () async {
      queue.sync([a, b, c]);
      queue.restart(once: ProbeMode.batch);
      queue.sync([a, b, c, ...targets]);
      await next();
      expect(started, [a, b, c]);
      expect(queue.mode, ProbeMode.manual);
      expect(queue[targets.first]?.phase, ProbePhase.idle);
      for (final job in jobs) {
        job.done.complete(ok);
      }
      await next();
      expect(queue.ready, 3);
      expect(queue.measured, 3);
      expect(queue.busy, isFalse);
      queue.sync([a, targets.first]);
      queue.sync([a, b, c, ...targets]);
      await next();
      expect(started, [a, b, c]);
    });
    test(
      'switching from standard to batch admits eight without repeats',
      () async {
        queue.changeNetwork(ProbeMode.standard);
        queue.sync(targets);
        await next();
        expect(started, targets.take(2));
        queue.changeMode(ProbeMode.batch);
        await next();
        expect(started, targets.take(8));
        expect(queue.queued, 3);
        expect(jobs.any((j) => j.cancelled), isFalse);
        jobs[1].done.complete(ok);
        await next();
        expect(started, targets.take(9));
        expect(queue.queued, 2);
        queue.changeMode(ProbeMode.manual);
        await next();
        expect(queue.busy, isFalse);
        expect(queue.ready, 1);
        expect(jobs.where((j) => j.cancelled), hasLength(8));
      },
    );

    test(
      'handover cancels Wi-Fi tasks and discards results, hints and grants',
      () async {
        queue.changeNetwork(ProbeMode.batch);
        queue.sync(targets);
        await next();
        jobs.first.done.complete(ok);
        await next();
        expect(queue.ready, 1);
        queue.changeNetwork(ProbeMode.manual);
        expect(queue.ready, 0);
        expect(queue.queued, 0);
        expect(jobs.skip(1).every((j) => j.cancelled), isTrue);
        for (final job in jobs.skip(1)) {
          job.done.complete(ok);
        }
        await next();
        expect(started, hasLength(9));
        expect(queue.ready, 0);
        queue.startOne(targets.last);
        await next();
        expect(started.last, targets.last);
        queue.changeNetwork(ProbeMode.manual);
        expect(jobs.last.cancelled, isTrue);
        expect(queue.busy, isFalse);
      },
    );

    test('stopping before a handover does not restart on Wi-Fi', () async {
      queue.sync([a, b]);
      queue.stop();
      queue.changeNetwork(ProbeMode.batch);
      await next();
      expect(jobs, isEmpty);
      queue.restart();
      await next();
      expect(started, [a, b]);
    });
  });

  test('rebuilds deduplicate and at most two probes start at once', () async {
    final seen = <ProbeTarget>[];
    final jobs = <_Task>[];
    final queue = SourceProbeQueue((key) {
      seen.add(key);
      jobs.add(_Task());
      return jobs.last;
    }, () {});
    queue.sync([a, b, c, a]);
    queue.sync([b, c, a]);
    await next();
    expect(seen, [a, b]);
    expect(queue[c]?.phase, ProbePhase.queued);
    jobs.first.done.complete(ok);
    await next();
    expect(seen, [a, b, c]);
    queue.stop();
    expect(queue.ready, 1);
    expect(jobs.last.cancelled, isTrue);
    expect(queue[c]?.phase, ProbePhase.stopped);
    queue.dispose();
  });

  test(
    'stop before scheduling, retry and dismiss ignore stale events',
    () async {
      final jobs = <_Task>[];
      int changes = 0;
      final queue = SourceProbeQueue(
        (_) {
          jobs.add(_Task());
          return jobs.last;
        },
        () {
          changes++;
        },
      );
      queue.sync([a]);
      queue.stop();
      queue.sync([a, b]);
      await next();
      expect(jobs, isEmpty);
      queue.restart();
      await next();
      expect(jobs, hasLength(2));
      queue.sync([b]);
      queue.sync([a, b]);
      expect(jobs.first.cancelled, isTrue);
      jobs.first.done.complete(ok);
      await next();
      expect(jobs, hasLength(3));
      expect(queue.ready, 0);
      final before = changes;
      queue.dispose();
      jobs.last.done.complete(ok);
      await next();
      expect(changes, before);
      expect(jobs.every((e) => e.cancelled), isTrue);
    },
  );

  const base = 'https://example.org/';
  Road row(String page) => Road(name: page, data: [page], identifier: ['第1集']);
  final roads = [row('/1'), row('/2'), row('/3')];
  late _Resolver resolver;
  setUp(() => resolver = _Resolver());

  test('prefetch is quiet during short videos, opening and credits boundary',() {
    const total=Duration(minutes:24);
    expect(NextEpisodeHint.nearEnd(const Duration(minutes:1),total),isFalse);
    expect(NextEpisodeHint.nearEnd(const Duration(minutes:23),total),isTrue);
    expect(NextEpisodeHint.nearEnd(const Duration(seconds:1435),total),isFalse);
    expect(NextEpisodeHint.nearEnd(const Duration(seconds:100),const Duration(minutes:2)),isFalse);
  });
  test('next hint needs explicit permission and never runs twice', () async {
    final owner=Object();
    bool allowed=false;
    final hint=NextEpisodeHint(create:()=>resolver, allowed:()=>allowed);
    await hint.prepare(owner,base,legacy:false);
    expect(resolver.urls,isEmpty);
    allowed=true;
    await hint.prepare(owner,'http://example.org/unsafe',legacy:false);
    expect(resolver.urls,isEmpty);
    await hint.prepare(owner,base,legacy:false);
    await hint.prepare(owner,base,legacy:false);
    expect(resolver.urls,[base]);
    expect(resolver.disposed,isTrue);
    expect(hint.take(owner,base,13)?.offset,13);
    expect(hint.take(owner,base,3),isNull);
  });
  test('network or episode changes discard the hint', () async {
    final owner=Object();
    for(final event in ['network','policy','line','source','expired']) {
      final local=_Resolver();
      var allowed=true;
      var now=DateTime(2026);
      final hint=NextEpisodeHint(create:()=>local, allowed:()=>allowed,clock:()=>now);
      await hint.prepare(owner,base,legacy:false);
      if(event=='network') hint.clear();
      if(event=='policy') allowed=false;
      if(event=='expired') now=now.add(const Duration(seconds:94));
      expect(hint.take(event=='source'?Object():owner,event=='line'?'${base}2':base,0),isNull);
      expect(hint.take(owner,base,0),isNull);
    }
  });
  test('prefetch failure does not bubble to the active player',()async{
    resolver.error=TimeoutException('offline');
    final hint=NextEpisodeHint(create:()=>resolver,allowed:()=>true);
    await hint.prepare(resolver,base,legacy:false);
    expect(hint.take(resolver,base,0),isNull);
    expect(resolver.disposed,isTrue);
  });

  test('resume probes exactly one matching episode and reuses only the playlist', () async {
    final owner = Object();
    final playlist = Road(name: 'line', data: ['/1','/8'], identifier: ['01','第 08 话']);
    var requests = 0;
    final job = SourceProbe('demo',base, (_) async {
      requests++;
      return [playlist];
    },resolver,(_,_) async => const Duration(milliseconds: 152),true,
      episodeLabel: 'EP8', owner: owner);
    final result = await job.run((_) {});
    expect(resolver.urls, ['${base}8']);
    expect(result.playlist!.reuse(owner, base, result.freshPage(DateTime.now()))!.single.data,
        ['/1','/8']);
    expect(requests,1);
    expect(result.playlist!.reuse(owner,base,
        result.freshPage(DateTime.now().add(const Duration(minutes: 3)))), isNull);
  });
  test('missing episode never silently probes the first one', () async {
    final job = SourceProbe('demo',base,(_) async => roads,resolver,
      (_,_) async => Duration.zero,true,episodeLabel:'12');
    final result=await job.run((_) {});
    expect(result.problem,'未匹配本集');
    expect(resolver.urls,isEmpty);
    expect(result.playlist,isNull);
  });

  test(
    'an address alone is not success, the first frame must arrive',
    () async {
      final frame = Completer<Duration>();
      final phases = <ProbePhase>[];
      final job = SourceProbe(
        'test',
        base,
        (_) async => roads,
        resolver,
        (_, _) => frame.future,
        true,
      );
      final result = job.run((s) => phases.add(s.phase));
      await next();
      expect(phases, [ProbePhase.resolving, ProbePhase.starting]);
      expect(resolver.disposed, isFalse);
      frame.complete(const Duration(milliseconds: 700));
      final state = await result;
      expect(state.phase, ProbePhase.ready);
      expect(state.elapsed!.inMilliseconds, greaterThanOrEqualTo(700));
      expect(state.page, '${base}1');
      expect(state.label, contains('首帧'));
      expect(state.label, isNot(contains('token')));
      expect(resolver.disposed, isTrue);
      expect(state.freshPage(state.finishedAt!), state.page);
      expect(
        state.freshPage(state.finishedAt!.add(const Duration(minutes: 2))),
        isNull,
      );
    },
  );

  test('one alternate can succeed, and the UI indicates both lines', () async {
    var opens = 0;
    final job = SourceProbe('test', base, (_) async => roads, resolver, (
      _,
      _,
    ) async {
      if (++opens == 1) throw const PlaybackOpenException();
      return Duration.zero;
    }, true);
    final result = await job.run((_) {});
    expect(result.road, 1);
    expect(result.label, contains('线路 1 → 2'));
    expect(result.page, '${base}2');
    expect(opens, 2);
  });

  test('resume leaves time for an alternate and ignores a late frame', () async {
    final lateFrame = Completer<Duration>();
    final attempts = <RuleCancelToken>[];
    final confirmed = <String>[];
    final job = SourceProbe('test', base, (_) async => roads, resolver, (media, token) {
      attempts.add(token);
      if (attempts.length == 1) return lateFrame.future;
      expect(attempts.first.isCancelled, isTrue);
      expect(token.isCancelled, isFalse);
      return Future.value(Duration.zero);
    }, true, firstRoadBudget: const Duration(milliseconds: 40),
      onVerified: (media) => confirmed.add(media.url));
    final result = await job.run((_) {});
    lateFrame.complete(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(result.road, 1);
    expect(attempts, hasLength(2));
    expect(confirmed.single, contains('/2/stream'));
  });

  test('a single usable line keeps its full frame budget', () async {
    final job = SourceProbe('test', base, (_) async => [roads.first], resolver,
        (media, token) async => const Duration(seconds: 11), true,
        firstRoadBudget: Duration.zero);
    expect((await job.run((_) {})).phase, ProbePhase.ready);
  });

  test('timeout in player never attempts a third line', () async {
    final job = SourceProbe('test', base, (_) async => roads, resolver, (
      _,
      _,
    ) async {
      throw const PlaybackOpenException(timedOut: true);
    }, true);
    final result = await job.run((_) {});
    expect(resolver.urls, hasLength(2));
    expect(result.label, contains('首帧超时'));
    expect(result.page, isNull);
  });

  test(
    'HTTP failure and resolution timeout are distinct from no list',
    () async {
      for (final item in [
        (const EpisodeHttpException(404, media: false), '播放页 HTTP 404'),
        (const EpisodeHttpException(444, media: true), '视频 HTTP 444'),
        (const VideoSourceTimeoutException(Duration(seconds: 15)), '解析超时'),
      ]) {
        resolver = _Resolver()..error = item.$1;
        final job = SourceProbe(
          'test',
          base,
          (_) async => roads,
          resolver,
          (_, _) async => fail('unexpected player'),
          true,
        );
        final result = await job.run((_) {});
        expect(result.problem, item.$2);
        expect(resolver.urls, hasLength(2));
        expect(result.phase, ProbePhase.failed);
      }
    },
  );

  test(
    'empty and invalid entries never start a player or local file',
    () async {
      for (final items in [
        <Road>[],
        [row('file:///tmp/other')],
      ]) {
        final job = SourceProbe(
          'test',
          base,
          (_) async => items,
          resolver,
          (_, _) async => fail('unexpected player'),
          true,
        );
        expect((await job.run((_) {})).phase, ProbePhase.failed);
        expect(resolver.urls, isEmpty);
      }
    },
  );

  test(
    'wrapped playlist timeout is labelled without private details',
    () async {
      final job = SourceProbe(
        'test',
        base,
        (_) async => throw const ChapterErrorException(
          'test',
          cause: NetworkException(
            type: NetworkExceptionType.receiveTimeout,
            message: 'private',
          ),
        ),
        resolver,
        (_, _) async => fail('unexpected player'),
        true,
      );
      final state = await job.run((_) {});
      expect(state.problem, '列表超时');
      expect(state.label, isNot(contains('private')));
    },
  );

  test(
    'a hung request has a deadline and cannot start late playback',
    () async {
      final delayed = Completer<List<Road>>();
      final job = SourceProbe(
        'test',
        base,
        (_) => delayed.future,
        resolver,
        (_, _) async => fail('late player'),
        false,
        budget: const Duration(milliseconds: 10),
      );
      final result = await job.run((_) {});
      expect(result.problem, '列表超时');
      delayed.complete(roads);
      await next();
      expect(resolver.cancelled, isTrue);
      expect(resolver.disposed, isTrue);
      expect(resolver.urls, isEmpty);
    },
  );

  test(
    'stop while waiting for first frame suppresses retry and success',
    () async {
      final frame = Completer<Duration>();
      final job = SourceProbe(
        'test',
        base,
        (_) async => roads,
        resolver,
        (_, _) => frame.future,
        true,
      );
      final result = job.run((_) {});
      await next();
      job.cancel();
      frame.completeError(const PlaybackOpenException());
      expect((await result).phase, ProbePhase.stopped);
      expect(resolver.urls, hasLength(1));
      expect(resolver.disposed, isTrue);
    },
  );

  test('hints follow exact pages and preserve history and other episodes', () {
    int pick({
      String? page,
      bool watched = false,
      int episode = 1,
      int road = 0,
    }) => initialOnlineRoad(
      roads,
      baseUrl: base,
      road: road,
      episode: episode,
      hasProgress: watched,
      documentStart: true,
      testedPage: page,
    );
    expect(pick(page: '${base}3'), 2);
    expect(pick(page: '${base}3', watched: true), 0);
    expect(pick(page: '${base}3', episode: 2), 0);
    expect(pick(page: '${base}3', road: 1), 1);
    expect(pick(page: '${base}3?changed=1'), 0);
    expect(pick(), 0);
  });
}
