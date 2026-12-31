import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/player/playback_startup.dart';
import 'package:kazumi/services/video_source/pending_media.dart';
import 'package:kazumi/services/video_source/road_fallback.dart';
import 'package:kazumi/modules/roads/road_module.dart';

void main() {
  test(
    'an early failed open survives initialization and later events',
    () async {
      final gate = PlaybackStartup();
      expect(gate.openError('Failed to open https://video.invalid/'), isTrue);
      gate.frameRendered();
      expect(await gate.wait(), StartupResult.failed);
    },
  );
  test('an unreadable file is an opening failure', () async {
    final gate = PlaybackStartup();
    expect(gate.openError('Failed to recognize file format'), isTrue);
    expect(await gate.wait(), StartupResult.failed);
  });
  test('TCP warnings and a seek do not prove success or failure', () async {
    final gate = PlaybackStartup();
    expect(gate.openError('tcp: ffurl_read returned EOF'), isFalse);
    gate.position(const Duration(seconds: 81));
    gate.position(const Duration(seconds: 81));
    expect(await gate.wait(timeout: Duration.zero), StartupResult.timedOut);
  });
  test(
    'progress enables playback and later errors cannot switch roads',
    () async {
      final gate = PlaybackStartup();
      gate.position(const Duration(milliseconds: 120));
      gate.position(const Duration(milliseconds: 510));
      expect(gate.openError('Failed to open segment'), isFalse);
      expect(await gate.wait(), StartupResult.advancing);
    },
  );
  test('a rendered frame confirms a paused first frame', () async {
    final gate = PlaybackStartup();
    gate.frameRendered();
    expect(await gate.wait(), StartupResult.rendered);
  });
  test('disposing a player completes its wait without retry', () async {
    final gate = PlaybackStartup();
    final f = gate.wait();
    gate.cancel();
    expect(gate.openError('Failed to open'), isFalse);
    expect(await f, StartupResult.cancelled);
  });
  test(
    'reject exactly the failed media request and accept a later candidate',
    () async {
      final queue = PendingMedia(delay: Duration.zero);
      final seen = <String>[];
      queue.consider('a', () => seen.add('wrong'));
      expect(queue.reject('favicon'), isFalse);
      expect(queue.reject('a'), isTrue);
      queue.consider('a', () => seen.add('rejected'));
      queue.consider('b', () => seen.add('right'));
      await Future<void>.delayed(const Duration(milliseconds: 6));
      expect(seen, ['right']);
      queue.reset();
    },
  );
  test(
    'a JavaScript answer or an episode switch cancels pending requests',
    () async {
      final q = PendingMedia(delay: Duration.zero);
      q.consider('old', () => fail('late callback'));
      q.reset();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    },
  );
  final roads = List.generate(
    3,
    (i) => Road(name: 'r$i', data: ['/e$i'], identifier: ['第01集']),
  );
  test(
    'fatal player rejection retries the same episode on another road',
    () async {
      final result = await resolveWithRoadFallback<int>(
        roads: roads,
        baseUrl: 'https://example.org',
        road: 0,
        episode: 1,
        isActive: () => true,
        resolve: (i) async {
          if (i == 0) throw const PlaybackOpenException();
          return i;
        },
      );
      expect(result, 1);
    },
  );
  test('failed media open never cascades to a third road', () async {
    final calls = <int>[];
    await expectLater(
      resolveWithRoadFallback<void>(
        roads: roads,
        baseUrl: 'https://example.org',
        road: 0,
        episode: 1,
        isActive: () => true,
        resolve: (i) async {
          calls.add(i);
          throw const PlaybackOpenException(timedOut: true);
        },
      ),
      throwsA(isA<PlaybackOpenException>()),
    );
    expect(calls, [0, 1]);
  });
}
