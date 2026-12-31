import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/platform/xring_o3.dart';
import 'package:kazumi/services/player/low_memory_mode.dart';
import 'package:kazumi/services/player/playback_cache_policy.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/video_source/source_probe_player.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';

PlaybackCachePlan _plan({
  bool mobile = false,
  bool local = false,
  bool o3 = true,
  LowMemoryMode mode = LowMemoryMode.auto,
}) =>
    PlaybackCachePlan.resolve(
      mode: mode,
      isMetered: mobile,
      isLocal: local,
      isXRingO3: o3,
    );

Map<String, String> _active(PlaybackCachePlan plan, {bool paused = false}) =>
    plan.properties(
      suspended: paused,
      managePrefetch: true,
      isXRingO3: true,
    );

void main() {
  test('only the exact XRing O3 profile matches', () {
    expect(XRingO3.matches('XRing', 'O3'), isTrue);
    expect(XRingO3.matches(' xring ', 'o3'), isTrue);
    expect(XRingO3.matches('XRing', 'O3 Pro'), isFalse);
    expect(XRingO3.matches('Other', 'O3'), isFalse);
    expect(XRingO3.matches('XRing', ''), isFalse);
  });

  test('O3 unmetered prefetch refills in batches with a smaller back cache', () {
    final plan = _plan();
    expect(plan.bufferSize, 64 << 20);
    expect(_active(plan), {
      'demuxer-max-bytes': (64 << 20).toString(),
      'demuxer-max-back-bytes': (16 << 20).toString(),
      'cache-secs': '90',
      'demuxer-readahead-secs': '1',
      'demuxer-hysteresis-secs': '45',
    });
  });

  test('metered and always-low modes retain the 2 MiB ceiling', () {
    for (final plan in [_plan(mobile: true), _plan(mode: LowMemoryMode.always)]) {
      expect(plan.bufferSize, 2 << 20);
      expect(_active(plan)['demuxer-max-back-bytes'], (2 << 20).toString());
      expect(_active(plan)['cache-secs'], '30');
      expect(_active(plan)['demuxer-hysteresis-secs'], '15');
    }
  });

  test('changing networks in the background keeps both read windows shut', () {
    for (final mobile in [false, true]) {
      final plan = _plan(mobile: mobile);
      final paused = _active(plan, paused: true);
      expect(paused['cache-secs'], '0');
      expect(paused['demuxer-readahead-secs'], '0');
      expect(paused['demuxer-hysteresis-secs'], '0');
      expect(_active(plan)['cache-secs'], mobile ? '30' : '90');
    }
  });

  test('opting out restores full buffering on both networks', () {
    for (final mobile in [false, true]) {
      final plan = _plan(mobile: mobile, mode: LowMemoryMode.never);
      expect(plan.bufferSize, 1500 << 20);
      expect(_active(plan)['cache-secs'], '36000');
      expect(_active(plan)['demuxer-hysteresis-secs'], '0');
    }
  });

  test('offline playback and other devices retain the original limits', () {
    expect(_plan(local: true, mobile: true).bufferSize, 1500 << 20);
    expect(_plan(local: true, mode: LowMemoryMode.always).bufferSize, 2 << 20);
    expect(_plan(o3: false, mobile: true).bufferSize, 2 << 20);
    final other = _plan(o3: false);
    expect(other.properties(
      suspended: false, managePrefetch: false, isXRingO3: false,
    ), {
      'demuxer-max-bytes': (1500 << 20).toString(),
      'demuxer-max-back-bytes': (1500 << 20).toString(),
    });
  });

  test('batch probes keep eight slots and preserve main decoder selection', () {
    expect(ProbeMode.batch.limit, 8);
    expect(firstFrameOptions['cache-on-disk'], 'no');
    expect(firstFrameOptions['cache-secs'], '1');
    expect(firstFrameOptions['demuxer-max-back-bytes'], '0');
    expect(firstFrameOptions.containsKey('hwdec'), isFalse);
    expect(firstFrameOptions.containsKey('vo'), isFalse);
  });

  test('cancelled probes never initialize a player or require storage', () async {
    final token = RuleCancelToken()..cancel();
    const source = VideoSource(
      url: 'https://example.invalid/test.mp4',
      offset: 0,
      type: VideoSourceType.online,
    );
    await expectLater(
      probeFirstFrame(Plugin.fromTemplate(), source, token),
      throwsA(isA<VideoSourceCancelledException>()),
    );
  });
}
