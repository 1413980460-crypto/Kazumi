import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/settings/source_probe_settings.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/services/player/history_playback_service.dart';
import 'package:kazumi/services/player/resume_recovery.dart';
import 'package:kazumi/services/player/resume_target.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart' show RuleCancelToken;
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/device.dart';

bool get _foreground =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

/// Shared by history, home and the player. A route dismissal or network
/// handover must invalidate a late winner before it can replace playback.
Future<OnlineVideoPlaybackArgs?> recoverResume(
  KazumiDialogTask task, {
  required BangumiItem show,
  required String original,
  required String label,
  required int offset,
}) async {
  if (!Platform.isAndroid || !_foreground || label.isEmpty ||
      GStorage.getSetting(SettingsKeys.privateMode)) {
    return null;
  }
  final network = MeteredNetworkService.transport.value;
  final mode = SourceProbePreferences.read().forNetwork(network);
  final plugins = inject<PluginsController>().pluginList;
  if (!mode.automatic || !plugins.any((p) => p.name != original)) return null;

  final cancel = RuleCancelToken();
  final progress = ValueNotifier<ResumeStatus>(
      (total: 0, searched: 0, testing: 0, starting: 0));
  void stop() {
    if (!cancel.isCancelled) cancel.cancel();
    task.cancel();
  }

  final lifecycle = AppLifecycleListener(onStateChange: (state) {
    if (state != AppLifecycleState.resumed) stop();
  });
  MeteredNetworkService.transport.addListener(stop);
  try {
    final args = await task.loading(
      builder: (context) => ValueListenableBuilder<ResumeStatus>(
        valueListenable: progress,
        builder: (context, state, _) => AlertDialog(
          title: const Text('正在自动换源'),
          content: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$original 暂时不可用，正在找 $label'),
              const SizedBox(height: 18),
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
              Text('已检索 ${state.searched}/${state.total} 个来源'),
              if (state.testing > 0)
                Text('验证中 ${state.testing} 路 · 等待首帧 ${state.starting} 路'),
              const SizedBox(height: 8),
              const Text('找到可播放的同一集后自动继续'),
            ]),
          actions: [
            TextButton(onPressed: task.cancel, child: const Text('取消')),
          ],
        ),
      ),
      barrierDismissible: true,
      onCancel: cancel.cancel,
      action: () => ResumeRecovery().find(
        show: show, original: original, label: label,
        offset: GStorage.getSetting(SettingsKeys.playResume) ? offset : 0,
        plugins: plugins, cancel: cancel, mode: mode, network: network,
        onProgress: (state) {
          if (!cancel.isCancelled) progress.value = state;
        },
        previouslyPlayed: {
          for (final item in inject<HistoryController>().histories)
            if (item.bangumiItem.id == show.id && item.entryKind == HistoryEntryKind.online &&
                historySeconds(item) > 0) item.adapterName,
        },
      ),
    );
    if (cancel.isCancelled || !_foreground ||
        MeteredNetworkService.transport.value != network) {
      return null;
    }
    if (args == null || !plugins.contains(args.plugin)) {
      KazumiDialog.showToast(message: '未找到能播放「$label」的备用源，可手动换源');
      return null;
    }
    return args;
  } finally {
    lifecycle.dispose();
    MeteredNetworkService.transport.removeListener(stop);
    if (!cancel.isCancelled) cancel.cancel();
    progress.dispose();
  }
}

Future<OnlineVideoPlaybackArgs?> _manual(KazumiDialogTask task, History item) async {
  final label = historyLabel(item);
  final proceed = await task.show<bool>(builder: (ctx) => AlertDialog(
    title: const Text('暂时无法续播'),
    content: Text('未能恢复 ${item.adapterName} 的 $label。可以换个来源继续观看。'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('换源看本集')),
    ],
  ));
  if (!proceed || !_foreground) return null;
  final info = InfoController(inject<CollectController>())..bangumiItem = item.bangumiItem;
  late Future<OnlineVideoPlaybackArgs?> choice;
  task.withContext((ctx) {
    choice = showPlaybackSources<OnlineVideoPlaybackArgs>(
      ctx, (_) => SourceSheet(infoController: info, switchLabel: label),
    );
  });
  final args = await task.wait(choice);
  if (args == null || !_foreground) return null;
  final resume = resumePoint(item, args.roads, baseUrl: args.plugin.baseUrl,
      original: false, testedPage: args.testedPage);
  if (resume == null) {
    KazumiDialog.showToast(message: '没有准确匹配到 $label，已保留原进度');
    return null;
  }
  return OnlineVideoPlaybackArgs(
    bangumiItem: item.bangumiItem, plugin: args.plugin,
    title: args.title, src: args.src, roads: args.roads,
    resume: resume, testedPage: args.testedPage,
  );
}

Future<void> resumeHistory(KazumiDialogController dialogs, History item) async {
  if (dialogs.isRunning) return;
  await dialogs.run((task) async {
    final token = RuleCancelToken();
    final result = await task.loading(
      message: '正在恢复进度',
      barrierDismissible: Platform.isAndroid || isDesktop(),
      onCancel: token.cancel,
      action: () => inject<HistoryPlaybackService>().open(item, cancelToken: token),
    );
    VideoPlaybackArgs? selected;
    switch (result) {
      case HistoryPlaybackReady(:final args):
        selected = args;
      case HistoryPlaybackUnavailable(:final reason):
        if (!Platform.isAndroid || item.entryKind == HistoryEntryKind.offline ||
            item.lastWatchEpisode < 1 || !_foreground) {
          KazumiDialog.showToast(message: reason);
          return;
        }
        selected = await recoverResume(task, show: item.bangumiItem,
            original: item.adapterName, label: historyLabel(item), offset: historySeconds(item));
        if (selected == null && _foreground) selected = await _manual(task, item);
    }
    if (selected != null && (!Platform.isAndroid || _foreground)) {
      task.withContext((ctx) => ctx.pushNamed('/video/', arguments: selected));
    }
  }, errorMessage: '暂时无法继续播放，请稍后重试');
}
