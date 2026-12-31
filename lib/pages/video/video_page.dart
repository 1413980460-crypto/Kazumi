import 'dart:async';
import 'package:kazumi/pages/video/fold_controls.dart';
import 'package:flutter_modular/flutter_modular.dart' show inject;
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/services/video_source/probe_playlist.dart';
import 'dart:io';
import 'package:kazumi/services/platform/webview_feature_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/services/video_source/road_fallback.dart';
import 'package:kazumi/services/video_source/direct_video.dart';

import 'package:canvas_danmaku/models/danmaku_content_item.dart';
import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart' as mobx;
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';
import 'package:window_manager/window_manager.dart';

import 'package:kazumi/bean/appbar/drag_to_move_bar.dart' as dtb;
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/media_error_widget.dart';
import 'package:kazumi/modules/download/download_module.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/download/download_episode_sheet.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/history/resume_playback.dart';
import 'package:kazumi/pages/player/episode_comments_sheet.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:kazumi/pages/player/player_item.dart';
import 'package:kazumi/pages/video/episode_selection_panel.dart';
import 'package:kazumi/pages/video/player_content_tabs.dart';
import 'package:kazumi/pages/video/video_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/pages/video/video_page_layout.dart';
import 'package:kazumi/pages/video/video_side_panel.dart';
import 'package:kazumi/pages/video/video_system_bars.dart';
import 'package:kazumi/services/player/pip_utils.dart';
import 'package:kazumi/services/player/resume_target.dart';
import 'package:kazumi/services/player/timed_shutdown_service.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/device.dart';
import 'package:kazumi/utils/episode_url.dart';

class VideoPage extends StatefulWidget {
  const VideoPage({
    super.key,
    required this.args,
    required this.playerController,
    required this.videoPageController,
    required this.historyController,
    required this.downloadController,
  });

  final VideoPlaybackArgs args;
  final PlayerController playerController;
  final VideoPageController videoPageController;
  final HistoryController historyController;
  final DownloadController downloadController;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

enum _Recovery { disabled, onFailure, verified }

class _VideoPageState extends State<VideoPage>
    with SingleTickerProviderStateMixin, WindowListener {
  PlayerController get playerController => widget.playerController;
  VideoPageController get videoPageController => widget.videoPageController;
  bool _didInitializePlayback = false;
  bool _isExiting = false;
  HistoryController get historyController => widget.historyController;
  DownloadController get downloadController => widget.downloadController;
  late bool playResume;
  bool showDebugLog = false;
  List<String> webviewLogLines = [];
  StreamSubscription<String>? _logSubscription;
  final FocusNode keyboardFocus =
      FocusNode(debugLabel: 'Video player shortcut scope');

  final _episodePanelKey = GlobalKey<EpisodeSelectionPanelState>();
  final _sidePanelKey = GlobalKey<VideoSidePanelState>();
  late TabController tabController;

  late final bool disableAnimations;

  StreamSubscription<SyncPlayChatMessage>? _syncChatSubscription;
  late final mobx.ReactionDisposer _pipModeListener;
  LocalHistoryEntry? _desktopPipEntry;
  late ModalRoute<Object?> _route;

  static const Duration _offlinePlayerInitDelay = Duration(milliseconds: 400);

  @override
  void initState() {
    super.initState();
    videoPageController.applyPlaybackArgs(widget.args);
    windowManager.addListener(this);

    tabController = TabController(length: 2, vsync: this);

    playResume = GStorage.getSetting(SettingsKeys.playResume);
    disableAnimations =
        GStorage.getSetting(SettingsKeys.playerDisableAnimations);
    _pipModeListener = mobx.reaction<bool>(
      (_) => videoPageController.isPip,
      _syncDesktopPipHistory,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Platform.isAndroid) {
      final size = MediaQuery.sizeOf(context);
      final hinge = horizontalFold(size, MediaQuery.displayFeaturesOf(context));
      final posture = (MediaQuery.orientationOf(context),
          canUseTabletop(context), hinge != null);
      // A manual exit only overrides the current posture. Unfolding and
      // folding again should work without closing the current episode.
      if (_posture != posture) {
        _posture = posture;
        _tabletop = null;
      }
    }
    if (_didInitializePlayback) {
      return;
    }
    _didInitializePlayback = true;
    _route = ModalRoute.of(context)!;
    closeOnExternalNavigation(_route);
    videoPageController.fullscreen.attach(_route);
    if (isDesktop()) {
      unawaited(videoPageController.fullscreen
          .initializeDesktop(windowManager.isFullScreen));
    }
    _initializePlayback();
  }

  void _initializePlayback() {
    if (videoPageController.isOfflineMode) {
      _initOfflineMode();
    } else {
      _initOnlineMode();
    }

    _syncChatSubscription =
        playerController.syncplay.chatStream.listen((event) {
      final localUsername =
          playerController.syncplay.syncplayController?.username ?? '';
      final String displayText = '${event.username}：${event.message}';

      if (playerController.danmaku.danmakuOn &&
          event.username != localUsername &&
          event.fromRemote) {
        playerController.danmaku.canvasController.addDanmaku(
          DanmakuContentItem(
            displayText,
            color: Colors.orange,
            isColorful: true,
            type: DanmakuItemType.bottom,
            extra: DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
    });
  }

  void _initOfflineMode() {
    final identity = videoPageController.currentHistoryIdentity;
    videoPageController.historyOffset = identity == null
        ? 0
        : videoPageController.getHistoryOffsetFor(identity);
    _revealCurrentEpisode();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(_offlinePlayerInitDelay);
      if (!mounted) {
        return;
      }

      await changeEpisode(
        videoPageController.selectedEpisode.episode,
        currentRoad: videoPageController.selectedEpisode.road,
        offset: videoPageController.historyOffset,
      );
    });
  }

  void _initOnlineMode() {
    videoPageController.historyOffset = 0;
    final args = widget.args as OnlineVideoPlaybackArgs;
    final pinned = args.resume;
    var progress = historyController.lastWatching(
        videoPageController.bangumiItem,
        videoPageController.currentPlugin.name);
    if (pinned != null) {
      videoPageController.resetEpisodeState(
        episode: pinned.episode, road: pinned.road,
      );
      if (playResume) videoPageController.historyOffset = pinned.offset;
    } else if (progress != null && progress.road >= 0 && progress.episode > 0) {
      if (videoPageController.roadList.length > progress.road) {
        if (videoPageController.roadList[progress.road].data.length >=
            progress.episode) {
          videoPageController.resetEpisodeState(
            episode: progress.episode,
            road: progress.road,
          );
          if (playResume) {
            videoPageController.historyOffset = progress.progress.inSeconds;
          }
        }
      }
    }
    if (Platform.isAndroid && pinned == null) {
      final current = videoPageController.selectedEpisode;
      final preferred = initialOnlineRoad(
        videoPageController.roadList,
        baseUrl: videoPageController.currentPlugin.baseUrl,
        road: current.road,
        episode: current.episode,
        testedPage: args.testedPage,
        documentStart: WebViewFeatureService.isDocumentStartScriptSupported,
        hasProgress: progress != null && progress.progress > Duration.zero,
      );
      if (preferred != current.road) {
        videoPageController.resetEpisodeState(
          episode: current.episode, road: preferred,
        );
      }
    }
    _revealCurrentEpisode();

    _logSubscription = videoPageController.logStream.listen((log) {
      if (mounted) {
        setState(() {
          webviewLogLines.add(log);
          if (webviewLogLines.length > 100) {
            webviewLogLines.removeAt(0);
          }
        });
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final c = videoPageController;
      unawaited(changeEpisode(
        c.selectedEpisode.episode,
        currentRoad: c.selectedEpisode.road,
        offset: c.historyOffset,
        recovery: args.verifiedStart != null
            ? _Recovery.verified
            : args.resume != null ? _Recovery.onFailure : _Recovery.disabled,
      ));
    });
  }

  late final _recoveryDialog = KazumiDialogController(context: () => context);
  int _playRequest = 0;

  void _reportRecovery(String label) {
    final c = videoPageController;
    KazumiDialog.showToast(message: '已切换到 ${c.currentPlugin.name} · $label'
        ' · 线路 ${c.playingEpisode!.road + 1}');
  }

  @override
  void dispose() {
    _recoveryDialog.dispose();
    clearExternalNavigationMark(_route);
    try {
      windowManager.removeListener(this);
    } catch (_) {}
    try {
      _syncChatSubscription?.cancel();
    } catch (_) {}
    try {
      _logSubscription?.cancel();
    } catch (_) {}
    _pipModeListener();
    _desktopPipEntry?.remove();
    _desktopPipEntry = null;
    if (!isDesktop()) {
      try {
        ScreenBrightnessPlatform.instance.resetApplicationScreenBrightness();
      } catch (_) {}
    }
    unawaited(videoPageController.fullscreen.close());
    keyboardFocus.dispose();
    tabController.dispose();
    TimedShutdownService().cancel();
    super.dispose();
  }

  @override
  void onWindowEnterFullScreen() {
    videoPageController.fullscreen.onDesktopFullscreenChanged(true);
  }

  @override
  void onWindowLeaveFullScreen() {
    videoPageController.fullscreen.onDesktopFullscreenChanged(false);
  }

  Uri? _episodeSite() {
    final c = videoPageController;
    if (c.isOfflineMode || !Platform.isAndroid) return null;
    final choice = c.selectedEpisode;
    if (choice.road < 0 || choice.road >= c.roadList.length) return null;
    final row = c.roadList[choice.road];
    if (choice.episode < 1 || choice.episode > row.data.length) return null;
    final base = c.currentPlugin.baseUrl;
    final link = normalizeEpisodeUrl(base, row.data[choice.episode - 1]);
    final uri = Uri.tryParse(link);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.port != 443 || uri.hasFragment ||
        uri.host != Uri.tryParse(base)?.host || uri.query.isNotEmpty ||
        directVideoFormat(link) != null) {
      return null;
    }
    return uri;
  }

  Future<void> _openEpisodeSite(Uri page) async {
    try {
      if (await launchUrl(page, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // Some devices have no browser registered.
    }
    if (mounted) KazumiDialog.showToast(message: '无法打开浏览器');
  }

  bool? _tabletop;
  (Orientation, bool, bool)? _posture;

  void _enterTabletop() => setState(() => _tabletop = true);

  bool _choosingSource = false;
  int _requestedOffset = 0;

  Future<void> _switchSource() async {
    final c = videoPageController;
    if (_isExiting || _choosingSource || c.isOfflineMode || c.isPip ||
        playerController.syncplay.hasSession || c.loading) return;
    final selected = c.selectedEpisode;
    final row = c.roadList.elementAtOrNull(selected.road);
    if (row == null || selected.episode < 1) return;
    final label = row.identifier.elementAtOrNull(selected.episode - 1)?.trim();
    if (label == null || label.isEmpty) {
      KazumiDialog.showToast(message: '缺少集数标记，请返回详情页选择来源');
      return;
    }
    _choosingSource = true;
    final resume = playerController.playback.playing;
    final current = playerController.playback.playerPosition.inSeconds;
    // A failed next episode can still leave the previous episode's end time
    // in the player. Never carry that position to a different episode.
    final offset = c.playingEpisode == selected && current > 0
        ? current : _requestedOffset;
    var changed = false;
    try {
      if (resume) await playerController.pause();
      if (!mounted || _isExiting) return;
      final info = InfoController(inject<CollectController>())..bangumiItem = c.bangumiItem;
      final args = await showPlaybackSources<OnlineVideoPlaybackArgs>(
        context, (_) => SourceSheet(infoController: info, switchLabel: label), height:.92,
      );
      if (args == null || !mounted || _isExiting || c.selectedEpisode != selected ||
          c.isPip || playerController.syncplay.hasSession) return;
      final preferred = args.testedPage == null ? null : args.roads.indexWhere(
          (road) => road.data.any((url) =>
              normalizeEpisodeUrl(args.plugin.baseUrl, url) == args.testedPage));
      final target = matchEpisode(args.roads, label, preferredRoad: preferred);
      if (target == null) {
        KazumiDialog.showToast(message: '新来源无法准确匹配「$label」，已保留原来源');
        return;
      }
      changed = true;
      _closeSidePanel();
      c.applyPlaybackArgs(args);
      await changeEpisode(target.episode, currentRoad: target.road, offset: offset,
          recovery: _Recovery.disabled);
      if (!mounted || _isExiting) return;
      _revealCurrentEpisode();
      if (c.errorMessage == null) KazumiDialog.showToast(message: '已切换到 ${args.plugin.name} · $label');
    } finally {
      _choosingSource = false;
      if (resume && !changed && mounted && !_isExiting &&
          c.selectedEpisode == selected && _route.isCurrent &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await playerController.play();
      }
    }
  }

  void _toggleDebugConsole() {
    setState(() {
      showDebugLog = !showDebugLog;
    });
  }

  /// Selection, previous/next controls and autoplay all enter here. A single
  /// request owns both the original attempt and at most one verified backup.
  Future<void> changeEpisode(
    int episode, {
    int currentRoad = 0,
    int offset = 0,
    _Recovery recovery = _Recovery.onFailure,
  }) async {
    if (!mounted || _isExiting) return;
    final request = ++_playRequest;
    _recoveryDialog.cancel();
    final c = videoPageController;
    final label = Platform.isAndroid && !c.isOfflineMode &&
            recovery != _Recovery.disabled && !c.isPip &&
            !playerController.syncplay.hasSession
        ? recoveryEpisodeLabel(c.roadList, currentRoad, episode)
        : null;
    bool active() => mounted && !_isExiting && request == _playRequest &&
        _route.isCurrent && !_choosingSource && !c.isPip &&
        !playerController.syncplay.hasSession &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

    await _openEpisode(episode, currentRoad, offset);
    if (label == null || !active()) return;
    if (recovery == _Recovery.verified) {
      if (c.playingEpisode != null) _reportRecovery(label);
      return;
    }
    // The controller has already tried the original site and its alternate
    // line. Cancellation or a successful line change must not start a search.
    if (c.errorMessage == null || c.playingEpisode != null) return;
    final original = c.currentPlugin;
    await _recoveryDialog.run((task) async {
      final backup = await recoverResume(task, show: c.bangumiItem,
          original: original.name, label: label, offset: offset);
      if (backup == null || !active() || c.errorMessage == null ||
          c.playingEpisode != null || !identical(c.currentPlugin, original)) {
        return;
      }
      final point = backup.resume!;
      _closeSidePanel();
      c.applyPlaybackArgs(backup);
      await _openEpisode(point.episode, point.road, point.offset);
      if (!active()) return;
      _revealCurrentEpisode();
      if (c.playingEpisode != null) _reportRecovery(label);
    }, errorMessage: '未找到可用的备用源，请点「换源看本集」');
  }

  Future<void> _openEpisode(int episode, int currentRoad, int offset) async {
    setState(() {
      _requestedOffset = offset;
      webviewLogLines.clear();
      showDebugLog = false;
    });
    await videoPageController.changeEpisode(episode,
        currentRoad: currentRoad,
        offset: offset,
        playerController: playerController);
  }

  void _revealCurrentEpisode() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _episodePanelKey.currentState?.revealCurrentEpisode();
    });
  }

  void _toggleSidePanel() => _sidePanelKey.currentState?.toggle();

  void _closeSidePanel() => _sidePanelKey.currentState?.close();

  // Only desktop PiP participates in local navigation.
  void _syncDesktopPipHistory(bool isPip) {
    if (!isDesktop()) return;
    if (isPip && _desktopPipEntry == null) {
      _desktopPipEntry = LocalHistoryEntry(
        impliesAppBarDismissal: false,
        onRemove: () {
          _desktopPipEntry = null;
          if (videoPageController.isPip) {
            videoPageController.isPip = false;
            unawaited(PipUtils.exitDesktopPIPWindow());
          }
        },
      );
      ModalRoute.of(context)!.addLocalHistoryEntry(_desktopPipEntry!);
    } else if (!isPip) {
      _desktopPipEntry?.remove();
      _desktopPipEntry = null;
    }
  }

  void _onBackPressed() {
    unawaited(Navigator.of(context).maybePop());
  }

  void pauseForTimedShutdown() {
    if (playerController.playback.playing) {
      playerController.pause();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) {
          setState(() => _isExiting = true);
          playerController.beginShutdown();
        }
      },
      child: Observer(builder: (context) {
        final bool isPip = videoPageController.isPip;
        return VideoSystemBars(
          fullscreen: videoPageController.isFullscreen,
          isPip: isPip,
          child: Scaffold(
            body: VideoPageLayout(
              fullscreen: videoPageController.isFullscreen,
              isPip: isPip,
              playerBuilder: (context, layout) => ColoredBox(
                color: Colors.black,
                child: Focus(
                  focusNode: keyboardFocus,
                  autofocus: true,
                  // Cleanup resets loading while the route is still visible.
                  child: _isExiting
                      ? const SizedBox.expand()
                      : Observer(builder: (_) => _buildPlayerBody(layout)),
                ),
              ),
              tabs: _buildTabBody(),
              details: _splitDetails(),
              tabletop: _tabletop,
              tabletopControls: FoldControls(
                player:playerController, title:videoPageController.title,
                onExit:()=>setState(()=>_tabletop=false),
              ),
              sidePanel: VideoSidePanel(
                key: _sidePanelKey,
                fullscreen: videoPageController.isFullscreen,
                disableAnimations: disableAnimations,
                onOpened: _revealCurrentEpisode,
                onClosed: keyboardFocus.requestFocus,
                child: _buildTabBody(onClose: _closeSidePanel),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _splitDetails() => Observer(builder: (_) {
    final c = videoPageController;
    final choice = c.selectedEpisode;
    final episode = c.roadList.elementAtOrNull(choice.road)
        ?.identifier.elementAtOrNull(choice.episode - 1);
    final theme = Theme.of(context);
    final offline = c.isOfflineMode;
    final info = offline ? '本地缓存' : '${c.currentPlugin.name}  ·  线路 ${choice.road + 1}';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 18, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text('${episode ?? '第 ${choice.episode} 集'}  ·  $info',
          maxLines: 2, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 8, children: [
          if (!offline && !playerController.syncplay.hasSession)
            FilledButton.tonalIcon(
              onPressed: c.loading ? null : _switchSource,
              icon: const Icon(Icons.swap_horiz_rounded, size: 19), label: const Text('换源看本集')),
          if (canUseTabletop(context))
            OutlinedButton.icon(
              onPressed: _enterTabletop,
              icon: const Icon(Icons.laptop_rounded, size: 19),
              label: const Text('悬停')),
          OutlinedButton.icon(
            onPressed: c.fullscreen.toggle,
            icon: const Icon(Icons.fullscreen_rounded, size: 20),
            label: const Text('全屏')),
        ]),
      ]),
    );
  });

  Widget _buildPlayerBody(VideoPlayerLayout layout) {
    final bool playerLoading = playerController.playback.loading;
    return Stack(
      children: [
        Positioned.fill(
          child: Stack(
            children: [
              if (videoPageController.loading ||
                  playerLoading ||
                  videoPageController.errorMessage != null)
                Container(
                  color: Colors.black,
                  child: Observer(builder: (context) {
                    final errorMessage = videoPageController.errorMessage;
                    if (errorMessage != null) {
                      final page = _episodeSite();
                      final choice = videoPageController.selectedEpisode;
                      return MediaErrorWidget(
                        onRetry: !videoPageController.isOfflineMode && Platform.isAndroid
                            ? () => changeEpisode(choice.episode, currentRoad: choice.road,
                                offset: _requestedOffset, recovery: _Recovery.disabled)
                            : null,
                        actions: [
                          if (Platform.isAndroid && !videoPageController.isOfflineMode &&
                              !playerController.syncplay.hasSession)
                            TextButton.icon(
                              onPressed: _switchSource,
                              icon: const Icon(Icons.swap_horiz_rounded),
                              label: const Text('换源看本集'),
                            ),
                          if (page != null)
                            TextButton.icon(
                              onPressed: () => _openEpisodeSite(page),
                              icon: const Icon(Icons.open_in_browser),
                              label: const Text('浏览器打开本集'),
                            ),
                        ],
                        title: '暂时无法播放',
                        errMsg: errorMessage,
                        icon: Icons.videocam_off_outlined,
                      );
                    }
                    return Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          LoadingIndicator(
                              color: Theme.of(context)
                                  .colorScheme
                                  .tertiaryContainer),
                          const SizedBox(height: 10),
                          Text(
                            videoPageController.loading
                                ? '视频资源解析中'
                                : '视频资源解析成功, 播放器加载中',
                            style: const TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    );
                  }),
                ),
              Visibility(
                visible: (videoPageController.loading || playerLoading) &&
                    showDebugLog,
                child: Container(
                  color: Colors.black,
                  child: Align(
                    alignment: Alignment.center,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: webviewLogLines.length,
                      itemBuilder: (context, index) {
                        return Text(
                          webviewLogLines[index],
                          style: const TextStyle(
                            color: Colors.white,
                          ),
                          textAlign: TextAlign.center,
                        );
                      },
                    ),
                  ),
                ),
              ),
              Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: EmbeddedNativeControlArea(
                      requireOffset: !videoPageController.isFullscreen,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back,
                                color: Colors.white),
                            onPressed: _onBackPressed,
                          ),
                          const Expanded(
                              child: dtb.DragToMoveArea(
                                  child: SizedBox(height: 40))),
                          IconButton(
                            icon: const Icon(Icons.refresh_outlined,
                                color: Colors.white),
                            onPressed: () {
                              changeEpisode(
                                  videoPageController.selectedEpisode.episode,
                                  offset: _requestedOffset,
                                  recovery: _Recovery.disabled,
                                  currentRoad:
                                      videoPageController.selectedEpisode.road);
                            },
                          ),
                          if (layout.hasSidePanel)
                            IconButton(
                              onPressed: _toggleSidePanel,
                              icon: const Icon(
                                Icons.menu_open_rounded,
                                color: Colors.white,
                              ),
                            ),
                          IconButton(
                            icon: Icon(
                                showDebugLog
                                    ? Icons.bug_report
                                    : Icons.bug_report_outlined,
                                color: Colors.white),
                            onPressed: _toggleDebugConsole,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Positioned.fill(
          child: playerLoading
              ? const SizedBox.shrink()
              : PlayerItem(
                  fillsWindow: layout.fillsWindow,
                  playerController: playerController,
                  videoPageController: videoPageController,
                  onToggleSidePanel:
                      layout.hasSidePanel ? _toggleSidePanel : null,
                  changeEpisode: changeEpisode,
                  onBackPressed: _onBackPressed,
                  keyboardFocus: keyboardFocus,
                  disableAnimations: disableAnimations,
                  pauseForTimedShutdown: pauseForTimedShutdown,
                ),
        ),
      ],
    );
  }

  Widget get episodePanel => Observer(builder: (context) {
        final downloads = <String, DownloadEpisode>{};
        if (!videoPageController.isOfflineMode) {
          for (final record in downloadController.records) {
            if (record.bangumiId != videoPageController.bangumiItem.id ||
                record.pluginName != videoPageController.currentPlugin.name) {
              continue;
            }
            for (final episode in record.episodes.values) {
              if (episode.episodePageUrl.isNotEmpty) {
                downloads[episodeUrlKey(episode.episodePageUrl)] = episode;
              } else if (episode.road >= 0 &&
                  episode.road < videoPageController.roadList.length) {
                // Older records have no URL; only match within their own road.
                final urls = videoPageController.roadList[episode.road].data;
                if (episode.episodeNumber > 0 &&
                    episode.episodeNumber <= urls.length) {
                  downloads[episodeUrlKey(urls[episode.episodeNumber - 1])] =
                      episode;
                }
              }
            }
          }
        }
        return EpisodeSelectionPanel(
          key: _episodePanelKey,
          title: videoPageController.title,
          roads: videoPageController.roadList,
          selectedRoad: videoPageController.selectedEpisode.road,
          selectedEpisode: videoPageController.selectedEpisode.episode,
          downloads: downloads,
          isOffline: videoPageController.isOfflineMode,
          onEpisodeSelected: (episode, road) {
            if (episode == videoPageController.selectedEpisode.episode &&
                road == videoPageController.selectedEpisode.road) {
              return;
            }
            _closeSidePanel();
            changeEpisode(episode, currentRoad: road);
          },
          onDownload: (road) => showAdaptiveBottomSheet<void>(
            context: context,
            builder: (context) => DownloadEpisodeSheet(
              road: road,
              videoPageController: videoPageController,
            ),
          ),
        );
      });

  Widget _buildTabBody({VoidCallback? onClose}) {
    final colors = Theme.of(context).colorScheme;
    final int episodeNum = videoPageController.commentsEpisode;

    Widget body = ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlayerContentTabs(
            controller: tabController,
            onEpisodesSelected: _revealCurrentEpisode,
            onTabletop: onClose == null && canUseTabletop(context)
                ? _enterTabletop : null,
            onSwitchSource: Platform.isAndroid && !videoPageController.isOfflineMode &&
                !playerController.syncplay.hasSession && !videoPageController.loading
                ? _switchSource : null,
            onClose: onClose,
          ),
          Expanded(
            child: TabBarView(
              controller: tabController,
              children: [
                episodePanel,
                EpisodeCommentsSheet(
                  episode: episodeNum,
                  selection: videoPageController.selectedEpisode,
                  videoPageController: videoPageController,
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (disableAnimations) {
      final child = body;
      body = Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child,
        ),
      );
    }
    return body;
  }
}
