import 'dart:async';
import 'package:kazumi/pages/history/history_controller.dart';
import 'package:kazumi/pages/popular/resume_shelf.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/pages/popular/featured_shows.dart';
import 'package:kazumi/pages/popular/feed_anchor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/widget/bangumi_mirror_error_widget.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/popular/popular_controller.dart';
import 'package:kazumi/bean/card/bangumi_card.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:window_manager/window_manager.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/platform/desktop_window_config.dart';
import 'package:kazumi/bean/appbar/drag_to_move_bar.dart' as dtb;
import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/utils/device.dart';

class PopularPage extends StatefulWidget {
  const PopularPage({
    super.key,
    required this.controller,
  });

  final PopularController controller;

  @override
  State<PopularPage> createState() => _PopularPageState();
}

class _PopularPageState extends State<PopularPage> {
  late final ScrollController scrollController;
  final _showTop = ValueNotifier(false);
  final _anchor = FeedAnchor();
  late final HistoryController _history;
  StreamSubscription<void>? _privacy;
  late bool _hideHistory;
  PopularController get popularController => widget.controller;

  @override
  void initState() {
    super.initState();
    _history=inject<HistoryController>();
    _hideHistory=GStorage.getSetting(SettingsKeys.privateMode);
    if(!_hideHistory) _history.init();
    _privacy=GStorage.watchSettings([SettingsKeys.privateMode]).listen((_){
      if (!mounted) return;
      setState(()=>_hideHistory=GStorage.getSetting(SettingsKeys.privateMode));
      if(!_hideHistory) _history.init();
    });
    scrollController = ScrollController(
      initialScrollOffset: popularController.scrollOffset,
    );
    scrollController.addListener(scrollListener);
    if (popularController.trendList.isEmpty) {
      popularController.queryBangumiByTrend();
    }
  }

  @override
  void dispose() {
    _privacy?.cancel();
    scrollController.removeListener(scrollListener);
    scrollController.dispose();
    _showTop.dispose();
    super.dispose();
  }

  void scrollListener() {
    popularController.scrollOffset = scrollController.offset;
    _showTop.value = scrollController.offset > 560;
    if (scrollController.position.pixels >=
            scrollController.position.maxScrollExtent - 200 &&
        !popularController.isLoadingMore) {
      KazumiLogger()
          .i('PopularPageController: Fetching next recommendation batch');
      if (popularController.currentTag != '') {
        popularController.queryBangumiByTag();
      } else {
        popularController.queryBangumiByTrend();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final showRating = GStorage.getSetting(SettingsKeys.showRating);
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final wide = box.maxWidth >= 570;
      final pad = wide ? 24.0 : 16.0;
      return Scaffold(
        body: CustomScrollView(
          controller: scrollController,
          physics: FeedScrollPhysics(_anchor),
          slivers: [
            SliverAppBar(
              pinned: true,
              toolbarHeight: wide ? 64 : 58,
              titleSpacing: pad,
              centerTitle: false,
              systemOverlayStyle: SysAppBar.overlayStyleOf(context),
              title: dtb.DragToMoveArea(child: Row(children: [
                _Brand(color: colors.primary),
                const SizedBox(width: 8),
                Flexible(child: Text('Kazumi', maxLines: 1,
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                    style: const TextStyle(fontWeight: FontWeight.w800,
                        fontSize: 23, letterSpacing: -.85))),
              ])),
              actions: [
                if (box.maxWidth > 435)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      backgroundColor: colors.surfaceContainer,
                      foregroundColor: colors.onSurfaceVariant,
                      alignment: Alignment.centerLeft,
                      fixedSize: Size((box.maxWidth * .29).clamp(148, 300), 38),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onPressed: () => context.pushNamed('/search/'),
                    icon: const Icon(Icons.search_rounded, size: 20),
                    label: const Text('搜索番剧', overflow: TextOverflow.ellipsis, maxLines: 1),
                  )
                else
                  IconButton(
                    tooltip: '搜索', onPressed: () => context.pushNamed('/search/'),
                    icon: const Icon(Icons.search_rounded),
                  ),
                if (wide) const SizedBox(width: 8),
                IconButton(tooltip: '历史记录',
                  onPressed: () => context.pushNamed('/settings/history/'),
                  icon: const Icon(Icons.history_rounded)),
                if (isDesktop() && !DesktopWindowConfig.showWindowButton)
                  IconButton(tooltip: '退出', onPressed: () => windowManager.close(),
                    icon: const Icon(Icons.close)),
                SizedBox(width: pad - 9),
              ],
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              sliver: Observer(builder: (_) {
                final c = popularController;
                final tag = c.currentTag;
                final recent = recentShows(_history.histories,hidden:_hideHistory || tag.isNotEmpty);
                final featured = c.trendList.take(3).toList(growable: false);
                final shows = (tag.isEmpty ? c.trendList : c.bangumiList)
                    .toList(growable: false);
                final showFeatured = featured.isNotEmpty && box.maxHeight >= 364;
                return SliverMainAxisGroup(slivers: [
                  if (showFeatured)
                    SliverToBoxAdapter(
                      child: FeaturedShows(
                        shows: featured, showRating: showRating,
                        onOpen: (item) => context.pushNamed('/info/', arguments: item),
                      ),
                    ),
                  if (recent.isNotEmpty) SliverToBoxAdapter(child:ResumeShelf(entries:recent)),
                  SliverToBoxAdapter(child: _categories(tag, wide)),
                  if (c.isLoadingMore)
                    const SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2)),
                  if (c.isTimeOut)
                    SliverToBoxAdapter(child: SizedBox(
                      height: 290,
                      child: BangumiMirrorErrorWidget(
                        onRetry: () {
                          if (tag.isEmpty) {
                            c.queryBangumiByTrend();
                          } else {
                            c.queryBangumiByTag();
                          }
                        },
                        onSettingsReturned: () { if (mounted) setState(() {}); },
                      ),
                    ))
                  else
                    contentGrid(shows, showRating, showFeatured, wide, recent.isNotEmpty),
                ]);
              }),
            ),
          ],
        ),
        floatingActionButton: ValueListenableBuilder<bool>(
          valueListenable: _showTop,
          builder: (_, show, _) => show ? FloatingActionButton.small(
            tooltip: '回到顶部',
            onPressed: () => scrollController.animateTo(0,
                duration: const Duration(milliseconds: 340), curve: Curves.easeOut),
            child: const Icon(Icons.arrow_upward_rounded),
          ) : const SizedBox.shrink(),
        ),
      );
    });
  }

  Widget _categories(String tag, bool wide) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(height: wide ? 62 : 56, child: Row(children: [
      Expanded(child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: 1 + defaultAnimeTags.length,
        separatorBuilder: (_, _) => SizedBox(width: wide ? 23 : 18),
        itemBuilder: (context, i) {
          final key = i == 0 ? '' : defaultAnimeTags[i-1];
          final selected = tag == key;
          return Semantics(
            selected: selected, button: true,
            child: InkWell(
              onTap: () => _selectTag(key),
              borderRadius: BorderRadius.circular(12),
              child: Center(child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 7),
                  Text(i == 0 ? '热门番组' : key,
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.25),
                    style: TextStyle(color: selected ? colors.onSurface : colors.onSurfaceVariant,
                        fontSize: selected ? 17 : 14, fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
                  const SizedBox(height: 5),
                  Container(width: 19, height: 3, decoration: BoxDecoration(
                    color: selected ? colors.primary : Colors.transparent,
                    borderRadius: BorderRadius.circular(2))),
                ],
              )),
            ),
          );
        },
      )),
      const SizedBox(width: 7),
      KazumiMenuButton(
        animated: true,
        style: const MenuStyle(maximumSize: WidgetStatePropertyAll(Size(240, 350))),
        menuChildren: [
          for (final key in ['', ...defaultAnimeTags])
            KazumiMenuItem(label: key.isEmpty ? '热门番组' : key,
                selected: key == tag, onPressed: () => _selectTag(key)),
        ],
        builder: (context, toggle) => TextButton.icon(
          onPressed: toggle,
          style: TextButton.styleFrom(
            minimumSize: const Size(42, 46),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            foregroundColor: colors.onSurface),
          icon: const Icon(Icons.tune_rounded, size: 19),
          label: Text(tag.isNotEmpty ? tag : '分类',
              textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2)),
        ),
      ),
    ]));
  }

  Widget contentGrid(List<BangumiItem> items, bool showRating, bool featured, bool wide, bool resume) {
    return SliverLayoutBuilder(builder: (context, constraints) {
      final width = constraints.crossAxisExtent;
      final count = width < 276 ? 2 : width < 455 ? 3 : width < 630 ? 4 :
          (width / 146).round().clamp(5, 10);
      final gap = width < 455 ? 11.0 : 16.0;
      final tile = (width - gap * (count - 1)) / count;
      final itemHeight = tile * 1.42 + 9 +
          MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3).scale(36);
      if (scrollController.hasClients && scrollController.position.hasPixels) {
        final header = (featured ? FeaturedShows.heightFor(context, width) : 0.0)
            + (resume ? ResumeShelf.heightFor(context) : 0) + (wide ? 62.0 : 56.0);
        _anchor.layout((columns: count, rowHeight: itemHeight + gap, header: header),
            scrollController.offset, items.length);
      }
      return SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          crossAxisCount: count,
          mainAxisExtent: itemHeight,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, i) => BangumiCardV(bangumiItem: items[i], showRating: showRating),
          childCount: items.length,
        ),
      );
    });
  }

  Future<void> _selectTag(String selected) async {
    if (!mounted || selected == popularController.currentTag) return;
    scrollController.animateTo(0,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    popularController.setCurrentTag(selected);
    if (selected.isEmpty) {
      popularController.clearBangumiList();
      if (popularController.trendList.isEmpty) {
        await popularController.queryBangumiByTrend();
      }
    } else {
      await popularController.queryBangumiByTag(type: 'init');
    }
  }
}

/// A folded K with a playback notch, rendered at the device pixel density.
class _Brand extends StatelessWidget {
  const _Brand({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _KMark(color), size: const Size(27, 27));
}

class _KMark extends CustomPainter {
  const _KMark(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()..color = color..strokeJoin = StrokeJoin.round;
    final ribbon = Path()
      ..moveTo(1, 4)..lineTo(7, 1)..lineTo(7, 26)..lineTo(1, 23)..close()
      ..moveTo(9, 11)..lineTo(18, 2)..lineTo(26, 2)..lineTo(14, 14)..close()
      ..moveTo(9, 16)..lineTo(14, 13)..lineTo(26, 25)..lineTo(18, 25)..close();
    canvas.drawPath(ribbon, ink);
  }
  @override
  bool shouldRepaint(_KMark oldDelegate) => color != oldDelegate.color;
}
