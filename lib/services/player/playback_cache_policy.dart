import 'dart:async';

import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/services/platform/xring_o3.dart';
import 'package:kazumi/services/player/low_memory_mode.dart';
import 'package:kazumi/utils/async_serial_queue.dart';
import 'package:media_kit/media_kit.dart';

/// With disk caching mpv counts packet metadata against its byte limits.
/// The time window also bounds how far ahead the player fetches media.
final class PlaybackCachePlan {
  const PlaybackCachePlan._(this.forwardMiB, this.backMiB,
      {this.seconds = 36000, this.refillAt = 0});

  final int forwardMiB;
  final int backMiB;
  final int seconds;
  final int refillAt;

  static const _full = PlaybackCachePlan._(1500, 1500);
  static const _low = PlaybackCachePlan._(2, 2);
  static const balanced = PlaybackCachePlan._(64, 16, seconds: 90, refillAt: 45);
  static const limited = PlaybackCachePlan._(2, 2, seconds: 30, refillAt: 15);

  static PlaybackCachePlan resolve({
    required LowMemoryMode mode,
    required bool isMetered,
    required bool isLocal,
    required bool isXRingO3,
  }) {
    final low = mode.isEnabled(isMetered: isMetered, isLocalPlayback: isLocal);
    if (!isXRingO3 || isLocal || mode == LowMemoryMode.never) {
      return low ? _low : _full;
    }
    return low ? limited : balanced;
  }

  int get bufferSize => forwardMiB * 1024 * 1024;

  Map<String, String> properties({
    required bool suspended,
    required bool managePrefetch,
    required bool isXRingO3,
  }) => {
        'demuxer-max-bytes': bufferSize.toString(),
        'demuxer-max-back-bytes': (backMiB * 1024 * 1024).toString(),
        if (managePrefetch) ...{
          'cache-secs': suspended ? '0' : seconds.toString(),
          'demuxer-readahead-secs': suspended ? '0' : '1',
        },
        if (isXRingO3)
          'demuxer-hysteresis-secs': suspended ? '0' : refillAt.toString(),
      };
}

class PlaybackCachePolicy {
  PlaybackCachePolicy({
    required bool Function() isLocalPlayback,
    required Player? Function() currentPlayer,
  })  : _isLocalPlayback = isLocalPlayback,
        _currentPlayer = currentPlayer;

  final bool Function() _isLocalPlayback;
  final Player? Function() _currentPlayer;
  final AsyncSerialQueue _writes = AsyncSerialQueue();
  bool _suspended = false;

  StreamSubscription<void>? _settingsSubscription;

  bool get networkAutomatic =>
      LowMemoryMode.current == LowMemoryMode.auto &&
      !_isLocalPlayback() &&
      MeteredNetworkService.isMetered;

  PlaybackCachePlan get _plan => PlaybackCachePlan.resolve(
        mode: LowMemoryMode.current,
        isMetered: MeteredNetworkService.isMetered,
        isLocal: _isLocalPlayback(),
        isXRingO3: XRingO3.active,
      );

  int get bufferSize => _plan.bufferSize;

  // Lifecycle and network changes share the same writer. A network switch
  // while paused must not restart prefetch in the background.
  Future<void> setPrefetchSuspended(bool suspended) {
    _suspended = suspended;
    return apply(restorePrefetch: true);
  }

  void startWatching() {
    if (_settingsSubscription != null) {
      return;
    }
    _settingsSubscription = LowMemoryMode.watch().listen((_) => _onChanged());
    MeteredNetworkService.listenable.addListener(_onChanged);
  }

  void stopWatching() {
    MeteredNetworkService.listenable.removeListener(_onChanged);
    unawaited(_settingsSubscription?.cancel());
    _settingsSubscription = null;
  }

  Future<void> apply({bool restorePrefetch = false}) async {
    final player = _currentPlayer();
    if (player == null) {
      return;
    }
    try {
      final pp = player.platform as NativePlayer;
      // A stale player's initialization must not block its replacement's writes.
      await pp.waitForPlayerInitialization;
      await _writes.run(() async {
        if (!identical(_currentPlayer(), player)) {
          return;
        }
        final options = _plan.properties(
          suspended: _suspended,
          managePrefetch: XRingO3.active || _suspended || restorePrefetch,
          isXRingO3: XRingO3.active,
        );
        for (final option in options.entries) {
          if (!identical(_currentPlayer(), player)) return;
          await pp.setProperty(option.key, option.value);
        }
      });
    } catch (e) {
      KazumiLogger().w(
        'PlaybackCachePolicy: failed to apply demuxer cache size',
        error: e,
      );
    }
  }

  void _onChanged() {
    unawaited(apply());
  }
}
