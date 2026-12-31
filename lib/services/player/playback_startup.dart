import 'dart:async';

enum StartupResult { rendered, advancing, failed, timedOut, cancelled }

/// Player.open only queues the request. Keep its first outcome even if it
/// arrives before the observer starts waiting or before the widget mounts.
final class PlaybackStartup {
  final _result = Completer<StartupResult>();
  Duration? _previous;

  void _finish(StartupResult value) {
    if (!_result.isCompleted) _result.complete(value);
  }

  void frameRendered() => _finish(StartupResult.rendered);
  void cancel() => _finish(StartupResult.cancelled);

  void position(Duration current) {
    if (_result.isCompleted || current <= Duration.zero) return;
    // A nonzero seek target alone is not evidence of moving playback.
    if (_previous != null && current > _previous!) {
      _finish(StartupResult.advancing);
    }
    _previous = current;
  }

  /// Ordinary connection warnings and later segment errors must not
  /// interrupt a stream that has already started.
  bool openError(String message) {
    if (_result.isCompleted) return false;
    if (!message.contains('Failed to open') &&
        !message.contains('Failed to recognize file format')) {
      return false;
    }
    _finish(StartupResult.failed);
    return true;
  }

  Future<StartupResult> wait({
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final timer = Timer(timeout, () => _finish(StartupResult.timedOut));
    try {
      return await _result.future;
    } finally {
      timer.cancel();
    }
  }
}

final class PlaybackOpenException implements Exception {
  const PlaybackOpenException({this.timedOut = false});
  final bool timedOut;
}
