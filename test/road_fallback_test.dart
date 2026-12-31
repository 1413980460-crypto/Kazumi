import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/services/video_source/road_fallback.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';

void main() {
  const base = 'https://example.org/';
  const timeout = VideoSourceTimeoutException(Duration(seconds: 15));
  const result = VideoSource(
    url: 'https://example.org/test.m3u8',
    offset: 65,
    type: VideoSourceType.online,
  );
  Road row(String path, [String title = '第01集']) =>
      Road(name: path, data: [path], identifier: [title]);
  late List<int> calls;
  late List<Road> roads;
  late bool active;

  setUp(() {
    calls = [];
    roads = [row('/1'), row('/2'), row('/3')];
    active = true;
  });

  Future<VideoSource> run(VideoSource Function(int) answer) =>
      resolveWithRoadFallback(
        roads: roads,
        baseUrl: base,
        road: 0,
        episode: 1,
        isActive: () => active,
        resolve: (r) async {
          calls.add(r);
          return answer(r);
        },
      );

  test('keeps a successful selection', () async {
    expect(await run((_) => result), same(result));
    expect(calls, [0]);
  });
  test('only the matching alternate is attempted after a timeout', () async {
    roads[1] = row('/2', '第02集');
    final source = await run((i) {
      if (i == 0) throw timeout;
      return result;
    });
    expect(calls, [0, 2]);
    expect(source.offset, 65);
  });
  test('never tries a third road', () async {
    await expectLater(
      run((_) => throw timeout),
      throwsA(isA<VideoSourceTimeoutException>()),
    );
    expect(calls, [0, 1]);
  });
  test('does not retry a cancellation or a parser error', () async {
    for (final issue in [
      const VideoSourceCancelledException(),
      StateError('parse'),
    ]) {
      calls.clear();
      await expectLater(run((_) => throw issue), throwsA(same(issue)));
      expect(calls, [0]);
    }
  });
  test('leaving or switching episodes stops a late retry', () async {
    await expectLater(
      run((_) {
        active = false;
        throw timeout;
      }),
      throwsA(isA<VideoSourceCancelledException>()),
    );
    expect(calls, [0]);
  });
  test('ignores repeated links, invalid rows and mismatched titles', () {
    final bad = [
      row('/1/'),
      row('https://example.org/1'),
      row('/3', '第02集'),
      row(''),
      row('/4', ''),
      row('file:///tmp/video'),
      Road(name: 'missing', data: [], identifier: []),
      Road(name: 'dup', data: ['/a', '/b'], identifier: ['第01集', '第01集']),
    ];
    expect(
      alternateRoad([row('/1'), ...bad], baseUrl: base, road: 0, episode: 1),
      isNull,
    );
    expect(alternateRoad(roads, baseUrl: base, road: 0, episode: 5), isNull);
    expect(alternateRoad(roads, baseUrl: base, road: 2, episode: 1), 0);
  });
  test('the only original road keeps its timeout', () async {
    roads = [row('/1')];
    await expectLater(run((_) => throw timeout), throwsA(same(timeout)));
    expect(calls, [0]);
  });
  group('same-episode site order', () {
    const site = 'https://www.cyfz.org';
    Road tab(String name, int road, String title, {int id = 123}) => Road(
      name: name,
      data: ['$site/vodplay/$id-1-$road.html'],
      identifier: [title],
    );
    List<Road> rows() => [
      tab('jsm3u8', 1, '第1集'),
      tab('cyfunC', 2, '第01集'),
      tab('cyfunB', 3, '第01集'),
    ];
    int choose(
      List<Road> set, {
      int current = 0,
      bool progress = false,
      String origin = site,
    }) => initialOnlineRoad(
      set,
      baseUrl: origin,
      road: current,
      episode: 1,
      hasProgress: progress,
      documentStart: true,
    );
    test('older WebViews keep the API default and can return to it', () {
      expect(
        initialOnlineRoad(
          rows(),
          baseUrl: site,
          road: 0,
          episode: 1,
          hasProgress: false,
          documentStart: false,
        ),
        0,
      );
      expect(
        alternateRoad(
          rows(),
          baseUrl: site,
          road: 2,
          episode: 1,
          preferSiteOrder: false,
        ),
        0,
      );
      expect(
        alternateRoad(
          rows(),
          baseUrl: site,
          road: 1,
          episode: 1,
          preferSiteOrder: false,
        ),
        0,
      );
    });
    test(
      'legacy playback keeps a manually selected road until it fails',
      () async {
        final sequence = <int>[];
        await resolveWithRoadFallback<void>(
          roads: rows(),
          baseUrl: site,
          road: 2,
          episode: 1,
          preferSiteOrder: false,
          isActive: () => true,
          resolve: (road) async {
            sequence.add(road);
            if (road == 2) throw timeout;
          },
        );
        expect(sequence, [2, 0]);
      },
    );
    test('three tabs and two tabs follow the website order', () {
      expect(choose(rows()), 2);
      expect(choose(rows()..removeLast()), 1);
      expect(choose(rows().take(1).toList()), 0);
    });
    test(
      'resume, explicit non-default, other sites and unknown tabs are preserved',
      () {
        expect(choose(rows(), progress: true), 0);
        expect(choose(rows(), current: 1), 1);
        expect(choose(rows(), origin: base), 0);
        expect(choose([rows().first, tab('other', 2, '第01集')]), 0);
      },
    );
    test('do not cross titles, skip episodes or jump between series', () {
      expect(choose([rows().first, tab('cyfunB', 2, '第02集')]), 0);
      expect(choose([rows().first, tab('cyfunB', 2, '第01集', id: 321)]), 0);
      expect(choose([rows().first, tab('cyfunB', 3, '第01集')]), 0);
      expect(choose([rows().first, tab('cyfunB', 2, '第1集 预告')]), 0);
    });
    test(
      'website road gets another same-episode road, not an index update',
      () {
        final set = rows();
        expect(alternateRoad(set, baseUrl: site, road: 0, episode: 1), 2);
        expect(alternateRoad(set, baseUrl: site, road: 2, episode: 1), 1);
        expect(set.first.name, 'jsm3u8');
      },
    );
    test('padded labels match only as entire episode numbers', () {
      int? pick(String a, String b) => alternateRoad(
        [row('/a', a), row('/b', b)],
        baseUrl: base,
        road: 0,
        episode: 1,
      );
      expect(pick('第1集', ' 第 001 集 '), 1);
      expect(pick('第02话', '第2话'), 1);
      expect(pick('第1集', '第01话'), isNull);
      expect(pick('第1集', '第01集 上'), isNull);
      expect(pick('第1.5集', '第01.5集'), isNull);
      expect(pick('第1集', '第10集'), isNull);
      expect(pick('第00集', '第0集'), isNull);
      expect(pick('SP1', 'SP01'), isNull);
    });
    test('deduplicate normalized labels', () {
      final dup = Road(
        name: 'dup',
        data: ['/a', '/b'],
        identifier: ['第1集', '第01集'],
      );
      expect(
        alternateRoad([row('/1'), dup], baseUrl: base, road: 0, episode: 1),
        isNull,
      );
    });
    test('a page failure and a rejected video share the same retry', () async {
      await expectLater(
        run(
          (i) => throw EpisodeHttpException(i == 0 ? 404 : 444, media: i != 0),
        ),
        throwsA(
          isA<EpisodeHttpException>().having((e) => e.status, 'http', 444),
        ),
      );
      expect(calls, [0, 1]);
    });
  });
}
