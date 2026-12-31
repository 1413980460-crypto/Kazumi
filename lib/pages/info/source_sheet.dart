import 'dart:async';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/bean/widget/tablet_layout.dart';
import 'package:kazumi/bean/dialog/adaptive_bottom_sheet.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/destructive_confirm_dialog.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/request/core/network_exception.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/captcha_verification_service.dart';
import 'package:kazumi/services/plugin/plugin_search_service.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/services/network/metered_network_service.dart';
import 'package:kazumi/pages/settings/source_probe_settings.dart';
import 'package:kazumi/services/video_source/source_probe.dart';
import 'package:kazumi/services/player/resume_target.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';
import 'package:url_launcher/url_launcher.dart';

part 'source_alias_dialog.dart';
part 'source_captcha_flow.dart';
part 'source_sheet_view.dart';

Future<T?> showPlaybackSources<T>(BuildContext context, WidgetBuilder builder,
    {double height = .88}) {
  if (!useTabletLayout(context) || MediaQuery.sizeOf(context).width < 760) {
    return showAdaptiveBottomSheet<T>(context:context,builder:builder,maxHeightFactor:height);
  }
  return showGeneralDialog<T>(
    context:context,
    useRootNavigator:false,
    barrierDismissible:true,
    barrierLabel:MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black38,
    transitionDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds:180),
    transitionBuilder: (context, animation, secondary, child) => SlideTransition(
      position: Tween(begin:const Offset(1,0), end:Offset.zero)
          .chain(CurveTween(curve:Curves.easeOutCubic)).animate(animation), child:child),
    pageBuilder: (context,_,_) => SafeArea(child: Align(
      alignment:Alignment.centerRight,
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460),
        child: Material(
          color:Theme.of(context).colorScheme.surface,
          clipBehavior:Clip.antiAlias,
          borderRadius:const BorderRadius.horizontal(left:Radius.circular(22)),
          child:Builder(builder:builder),
        ),
      ),
    )),
  );
}

class SourceSheet extends StatefulWidget {
  const SourceSheet({super.key, required this.infoController, this.switchLabel});

  final String? switchLabel;

  final InfoController infoController;

  @override
  State<SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<SourceSheet> with KazumiDialogOwner {
  final CollectController _collectController = inject<CollectController>();
  final PluginsController _pluginsController = inject<PluginsController>();
  final Map<String, String> _sourceKeywords = {};

  late final String _keyword;
  late final String? _episodeLabel;
  History? _history;
  History? _lastEpisode(int id) {
    if (!Platform.isAndroid || GStorage.getSetting(SettingsKeys.privateMode)) return null;
    final matches = inject<HistoryController>().histories.where((item) =>
        item.entryKind == HistoryEntryKind.online &&
        item.bangumiItem.id == id && item.lastWatchEpisode > 0);
    if (matches.isEmpty) return null;
    final last = matches.reduce((a,b) => a.lastWatchTime.isAfter(b.lastWatchTime) ? a : b);
    return last;
  }
  late final PluginSearchService _searchService;
  late final _SourceCaptchaFlow _captchaFlow;

  @override
  void initState() {
    super.initState();
    final item = widget.infoController.bangumiItem;
    if (widget.switchLabel == null) _history = _lastEpisode(item.id);
    _episodeLabel = widget.switchLabel ?? (_history == null ? null : historyLabel(_history!));
    _keyword = item.nameCn.isEmpty ? item.name : item.nameCn;
    _searchService = PluginSearchService(
      infoController: widget.infoController,
      pluginsController: _pluginsController,
    );
    _captchaFlow = _SourceCaptchaFlow(
      onVerified: _showVerifiedResult,
      onCancelled: (plugin) => _retry(plugin.name),
    );
    _searchService.queryAllSource(_keyword);
  }

  @override
  void dispose() {
    _searchService.cancel();
    _captchaFlow.dispose();
    super.dispose();
  }

  String _keywordFor(String name) => _sourceKeywords[name] ?? _keyword;

  Plugin _pluginFor(String name) =>
      _pluginsController.pluginList.firstWhere((plugin) => plugin.name == name);

  void _querySource(String keyword, String pluginName) {
    final trimmed = keyword.trim();
    if (!mounted || trimmed.isEmpty) return;
    setState(() => _sourceKeywords[pluginName] = trimmed);
    _searchService.querySource(trimmed, pluginName);
  }

  void _retry(String name) => _querySource(_keywordFor(name), name);

  void _showVerifiedResult(Plugin plugin, String pageHtml) {
    if (!mounted) return;
    if (_searchService.applyHarvestedSearchResult(plugin.name, pageHtml)) {
      KazumiDialog.showToast(message: '验证成功');
      return;
    }
    _captchaFlow.showSuccess(
      plugin.name,
      onComplete: () => _retry(plugin.name),
    );
  }

  Future<void> _openInBrowser(String name) async {
    final plugin = _pluginFor(name);
    final targetUrl = plugin.usesApiSearch
        ? plugin.baseUrl
        : plugin.searchURL.replaceAll(
            '@keyword',
            Uri.encodeQueryComponent(_keywordFor(name)),
          );
    try {
      if (await launchUrl(Uri.parse(targetUrl),
          mode: LaunchMode.externalApplication)) {
        return;
      }
    } catch (error) {
      KazumiLogger().w('SourceSheet: failed to open browser', error: error);
    }
    if (mounted) KazumiDialog.showToast(message: '无法打开浏览器，请稍后重试');
  }

  Future<void> _openSearchItem(String name, SearchItem searchItem, ProbeState? probe) async {
    if (dialogs.isRunning) return;
    final plugin = _pluginFor(name);
    await dialogs.run((task) async {
      final cancelToken = RuleCancelToken();
      final testedPage = probe?.freshPage(DateTime.now());
      final prepared = probe?.playlist?.reuse(plugin, plugin.baseUrl, testedPage);
      final roads = prepared ?? await task.loading<List<Road>>(
        message: '正在获取播放列表',
        barrierDismissible: true,
        onCancel: cancelToken.cancel,
        action: () =>
            plugin.queryChapterRoads(searchItem.src, cancelToken: cancelToken),
      );
      if (roads.isEmpty) throw ChapterErrorException(plugin.name);
      final history = _history;
      final same = history?.adapterName == name && history?.lastSrc == searchItem.src;
      final show = widget.infoController.bangumiItem;
      final resume = history != null &&
          (same || exactShow([searchItem], [show.nameCn, show.name]) != null)
          ? resumePoint(history, roads, baseUrl: plugin.baseUrl, original: same,
              testedPage: prepared == null ? null : testedPage)
          : null;
      final args = OnlineVideoPlaybackArgs(
        bangumiItem: widget.infoController.bangumiItem,
        plugin: plugin,
        title: searchItem.name,
        src: searchItem.src,
        roads: roads,
        testedPage: prepared == null ? null : testedPage,
        resume: resume,
      );
      task.withContext((context) {
        if (widget.switchLabel != null) {
          Navigator.of(this.context).pop(args);
        } else {
          context.pushNamed('/video/', arguments: args);
        }
      });
    }, onError: (error, stackTrace) {
      KazumiLogger().w('SourceSheet: failed to query playlist', error: error);
      final cause = error is ChapterErrorException ? error.cause : error;
      final message = switch (cause) {
        NetworkException(type: NetworkExceptionType.connectionTimeout) =>
          '连接 $name 超时，请重试或换源',
        NetworkException(type: NetworkExceptionType.receiveTimeout) =>
          '获取 $name 播放列表超时，请重试或换源',
        NetworkException(type: NetworkExceptionType.connectionError) =>
          '连接 $name 失败，请重试或换源',
        NetworkException(statusCode: final int status) =>
          '$name 返回 HTTP $status，未能获取播放列表',
        null => '$name 未解析出播放线路，请检查规则或换源',
        _ => '未能获取播放列表，请重试或选择其他结果',
      };
      KazumiDialog.showToast(message: message);
    });
  }

  void _showAliasPicker(String pluginName) {
    if (widget.infoController.bangumiItem.alias.isEmpty) {
      KazumiDialog.showToast(message: '无可用别名，试试修改检索关键词');
      return;
    }
    _showAliasPickerDialog(
      sourceName: pluginName,
      aliases: widget.infoController.bangumiItem.alias,
      onAliasSelected: (alias) => _querySource(alias, pluginName),
      onAliasesChanged: () => _collectController
          .updateLocalCollect(widget.infoController.bangumiItem),
    );
  }

  void _showCustomKeyword(String pluginName) => _showCustomKeywordDialog(
        initialKeyword: _keywordFor(pluginName),
        sourceName: pluginName,
        onSubmit: (keyword) {
          final item = widget.infoController.bangumiItem;
          if (!item.alias.contains(keyword)) {
            item.alias.add(keyword);
            _collectController.updateLocalCollect(item);
          }
          _querySource(keyword, pluginName);
        },
      );

  @override
  Widget build(BuildContext context) => Observer(
        builder: (context) {
          // Snapshot observable values here; lazy list builders are not tracked.
          final groupsByName = {
            for (final plugin in _pluginsController.pluginList)
              plugin.name: _SourceSearchGroup(
                name: plugin.name,
                keyword: _keywordFor(plugin.name),
                status: widget.infoController.pluginSearchStatus[plugin.name] ??
                    PluginSearchStatus.pending,
                results: <SearchItem>[],
              ),
          };
          final seenBySource = <String, Set<String>>{};
          String? firstResultSource;
          // Responses follow completion order; groups keep configured order.
          for (final response
              in widget.infoController.pluginSearchResponseList) {
            final group = groupsByName[response.pluginName];
            if (group == null) continue;
            final seen = seenBySource.putIfAbsent(group.name, () => <String>{});
            for (final result in response.data) {
              if (seen.add(result.src)) group.results.add(result);
            }
            if (group.hasResults) firstResultSource ??= group.name;
          }
          return _SourceSheetView(
            keyword: _keyword,
            episodeLabel: _episodeLabel,
            groups: groupsByName.values.toList(),
            firstResultSource: firstResultSource,
            onSourceSearch: _showCustomKeyword,
            onSourceAliasSearch: _showAliasPicker,
            onRetry: _retry,
            onVerify: (name) =>
                _captchaFlow.start(_pluginFor(name), _keywordFor(name)),
            onOpenBrowser: _openInBrowser,
            pluginFor: _pluginFor,
            onPlay: _openSearchItem,
            onClose: () => Navigator.of(context).pop(),
          );
        },
      );
}
