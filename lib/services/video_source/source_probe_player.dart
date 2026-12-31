import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/network/system_proxy_service.dart';
import 'package:kazumi/services/platform/platform_environment_service.dart';
import 'package:kazumi/services/platform/xring_o3.dart';
import 'package:kazumi/services/player/playback_startup.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/services/video_source/video_source_format.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

// Each first-frame probe owns a short-lived demuxer. Keep the compressed
// packets in its existing 2 MiB window and avoid per-probe disk cache files.
const firstFrameOptions = {
  'cache-on-disk': 'no',
  'cache-secs': '1',
  'demuxer-max-back-bytes': '0',
  'demuxer-donate-buffer': 'no',
  // Limit the software decoder fallback when several probes run together.
  'vd-lavc-threads': '2',
};

/// No player page, audio output, history, or shared playback state.
Future<Duration> probeFirstFrame(
  Plugin plugin,
  VideoSource source,
  RuleCancelToken token, {
  int startAtSeconds = 0,
}) async {
  if (token.isCancelled) throw const VideoSourceCancelledException();
  final timer = Stopwatch()..start();
  final player = Player(
    configuration: PlayerConfiguration(
      bufferSize: 2 * 1024 * 1024,
      adBlocker:
          plugin.adBlocker || GStorage.getSetting(SettingsKeys.forceAdBlocker),
    ),
  );
  final native = player.platform! as NativePlayer;
  final gate = PlaybackStartup();
  final errors = player.stream.error.listen(gate.openError);
  bool closed = false;
  void check() {
    if (closed || token.isCancelled) {
      throw const VideoSourceCancelledException();
    }
  }

  Future<void> open() async {
    String vo = GStorage.getSetting(SettingsKeys.androidVideoRenderer);
    if (vo == 'auto') {
      final sdk = await PlatformEnvironmentService.getAndroidSdkVersion();
      vo = sdk >= 34 ? 'gpu-next' : 'gpu';
    }
    check();
    final hardware =
        vo == 'mediacodec_embed' ||
        GStorage.getSetting(SettingsKeys.hAenable) == true;
    final video = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        vo: vo,
        enableHardwareAcceleration: hardware,
        hwdec: vo == 'mediacodec_embed'
            ? 'mediacodec'
            : hardware
            ? GStorage.getSetting(SettingsKeys.hardwareDecoder)
            : 'no',
        enableAndroidSurfaceProducer: false,
        androidAttachSurfaceAfterVideoParameters: false,
      ),
    );
    // media_kit attaches the output in a post-frame callback. A silent probe
    // can start while the UI is completely idle, especially on resume.
    SchedulerBinding.instance.ensureVisualUpdate();
    await native.setProperty('ao', 'null');
    if (XRingO3.active) {
      for (final option in firstFrameOptions.entries) {
        check();
        await native.setProperty(option.key, option.value);
      }
    }
    check();
    await player.setAudioTrack(AudioTrack.no());
    await player.setVolume(0);
    if (GStorage.getSetting(SettingsKeys.proxyEnable)) {
      final url = ProxyUtils.getFormattedProxyUrl(
        GStorage.getSetting(SettingsKeys.proxyUrl),
      );
      if (url != null) await native.setProperty('http-proxy', url);
    } else if (SystemProxyService.isActive) {
      final proxy = SystemProxyService.proxyFor('https');
      if (proxy != null) {
        await native.setProperty(
          'http-proxy',
          'http://${proxy.$1}:${proxy.$2}',
        );
      }
    }
    if (source.format == VideoSourceFormat.hls) {
      await native.setProperty('demuxer-lavf-format', 'hls');
    }
    check();
    await player.open(
      Media(source.url,
          start: startAtSeconds > 0 ? Duration(seconds: startAtSeconds) : null,
          httpHeaders: plugin.buildHttpHeaders()),
      // mpv can paint a paused first frame without continuing playback.
      play: !XRingO3.active,
    );
    check();
    await video.waitUntilFirstFrameRendered;
    // Android may signal when the texture is resized. Also require a current
    // frame in mpv's video output. Audio position and metadata aren't proof.
    while (true) {
      check();
      final frame = await native.getProperty('video-frame-info/interlaced');
      // Some streams open the intro but cannot seek to the saved segment.
      // Allow a small keyframe preroll, but not a jump back to the start.
      final atTarget = startAtSeconds <= 0 ||
          player.state.position.inSeconds >= startAtSeconds - 4;
      if (atTarget && (frame == 'yes' || frame == 'no') &&
          await native.getProperty('vo-configured') == 'yes') {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
    }
  }

  try {
    final result = await Future.any([
      gate.wait(),
      open().then((_) => StartupResult.rendered),
      token.whenCancel.then((_) => StartupResult.cancelled),
    ]);
    check();
    if (result != StartupResult.rendered) {
      throw PlaybackOpenException(timedOut: result == StartupResult.timedOut);
    }
    // Record before tearing down mpv, which can block on pending I/O.
    return timer.elapsed;
  } on VideoSourceCancelledException {
    rethrow;
  } on PlaybackOpenException {
    rethrow;
  } catch (_) {
    throw const PlaybackOpenException();
  } finally {
    closed = true;
    gate.cancel();
    await errors.cancel();
    await player.dispose();
  }
}
