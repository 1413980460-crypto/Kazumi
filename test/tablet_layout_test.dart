import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/card/bangumi_timeline_card.dart';
import 'package:kazumi/bean/widget/tablet_layout.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_layout.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/my/watch_stats.dart';
import 'package:kazumi/pages/collect/collect_library_view.dart';
import 'package:kazumi/pages/my/my_space_view.dart';
import 'package:kazumi/pages/my/my_tablet_view.dart';

BangumiItem _show(int i) => BangumiItem.fromJson({
  'id': i + 1,
  'name_cn': '作品$i 很长的番剧中文标题用于测试折行',
  'name': 'Title $i',
  'date': '2026-01-01',
  'images': <String, String>{},
  'rating': {'score': 8.4},
});

Widget _library(CollectLayout layout, {int count = 12, VoidCallback? findShows}) =>
    CollectLibraryView(
      entries: List.generate(
        count,
        (i) => CollectedBangumi(_show(i), DateTime(2026, 1, i + 1), 1),
      ),
      layout: layout,
      onLayoutChanged: (_) {},
      onFindShows: findShows,
      ratingLabelOf: (_) => '评分 8.4',
      showRating: true,
      canEdit: (_) => true,
      onOpen: (_) {},
      onChangeType: (_, _) {},
    );

void main() {
  const inner = Size(2364, 1672);
  const outer = Size(1168, 1712);

  Future<void> show(WidgetTester tester, Size size, Widget body, {double scale = 1}) async {
    final view = tester.view;
    view.devicePixelRatio = 2.75;
    view.physicalSize = size;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: Padding(
                padding: EdgeInsets.only(left: size.width > size.height ? 76 : 0, top: 110),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('cover screen and rotated phone keep the phone UI', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in [inner, inner.flipped, outer, outer.flipped]) {
      await show(
        tester,
        size,
        Builder(builder: (context) => Text(useTabletLayout(context) ? 'tablet' : 'phone')),
      );
      expect(find.text(size.shortestSide == 1672 ? 'tablet' : 'phone'), findsOneWidget);
    }
  });

  for (final scale in [1.0, 1.6]) {
    testWidgets('schedule handles long titles and ratings at $scale', (tester) async {
      addTearDown(tester.view.reset);
      final height = BangumiTimelineCard.heightFor(TextScaler.linear(scale), dense: true);
      bool tapped = false;
      await show(
        tester,
        inner,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 226,
            height: height,
            child: BangumiTimelineCard(
              bangumiItem: _show(1),
              dense: true,
              showRating: true,
              isWatching: true,
              onTap: () => tapped = true,
            ),
          ),
        ),
        scale: scale,
      );
      expect(find.text('8.4'), findsOneWidget);
      if (scale == 1) expect(height, lessThanOrEqualTo(112));
      await tester.tap(find.byType(BangumiTimelineCard));
      expect(tapped, isTrue);
    });
    testWidgets('my tablet has compact controls and accessible actions at $scale', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      MyDestination? destination;
      for (final size in [inner, inner.flipped]) {
        await show(
          tester,
          size,
          MyTabletView(
            stats: WatchStats(
              watchedEpisodeCount: 230,
              watchedBangumiCount: 20,
              week: List.generate(7, (i) => (date: DateTime(2026, 1, i + 1), episodes: i)),
            ),
            ruleCount: 12,
            onOpen: (item) => destination = item,
          ),
          scale: scale,
        );
        expect(find.text('近 7 天 · 21 集'), findsOneWidget);
        expect(find.text('12 条'), findsOneWidget);
        if (scale == 1) expect(find.text('存储管理').hitTestable(), findsOneWidget);
        await tester.tap(find.text('历史记录'));
        expect(destination, MyDestination.history);
      }
    });

    for (final layout in CollectLayout.values) {
      testWidgets('collection $layout supports both inner orientations at $scale', (
        tester,
      ) async {
        addTearDown(tester.view.reset);
        for (final size in [inner, inner.flipped]) {
          await show(tester, size, _library(layout), scale: scale);
          expect(find.textContaining('作品'), findsWidgets);
          if (layout == CollectLayout.cards && size == inner && scale == 1) {
            final grid = tester.widget<SliverGrid>(find.byType(SliverGrid).first);
            expect(
              (grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount)
                  .crossAxisCount,
              5,
            );
          }
        }
      });
    }
  }

  testWidgets('empty library has a search route and category recovery', (tester) async {
    addTearDown(tester.view.reset);
    bool opened = false;
    await show(
      tester,
      inner,
      _library(CollectLayout.list, count: 0, findShows: () => opened = true),
    );
    await tester.tap(find.text('搜索番剧'));
    expect(opened, isTrue);
    await show(tester, inner, _library(CollectLayout.list));
    await tester.tap(find.text('想看'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看全部'));
    await tester.pumpAndSettle();
    expect(find.textContaining('作品'), findsWidgets);
    await tester.tap(find.byTooltip('搜索收藏'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nomatch');
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除搜索'));
    await tester.pumpAndSettle();
    expect(find.textContaining('作品'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
