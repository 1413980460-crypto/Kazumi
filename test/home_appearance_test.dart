import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/settings/color_type.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/pages/popular/featured_shows.dart';
import 'package:kazumi/pages/popular/feed_anchor.dart';

void main() {
  test('a five-to-three-column change keeps the same show near the top', () {
    final anchor = FeedAnchor();
    const expanded = (columns: 5, header: 270.0, rowHeight: 250.0);
    const outer = (columns: 3, header: 240.0, rowHeight: 230.0);
    const prior = 270 + 250 * 5.25;
    anchor.layout(expanded, prior, 80);
    expect(anchor.take(), isNull);
    anchor.layout(outer, prior, 80);
    final folded = anchor.take()!;
    // Show 27 (zero-based) moves from row 5 to row 9.
    expect(folded, 240 + 230 * 9.25);
    anchor.layout(expanded, folded, 80);
    expect(anchor.take(), closeTo(prior, .01));
    anchor.layout(outer, 0, 80);
    expect(anchor.take(), isNull);
  });

  test('header progress survives resizing, ordinary rebuilds do not jump', () {
    final anchor = FeedAnchor();
    const expanded = (columns: 5, header: 270.0, rowHeight: 250.0);
    const outer = (columns: 3, header: 240.0, rowHeight: 230.0);
    anchor.layout(expanded, 135, 24);
    anchor.layout(outer, 135, 24);
    expect(anchor.take(), 120);
    anchor.layout(outer, 135, 36);
    expect(anchor.take(), isNull);
  });

  test('both palettes give text contrast and the old green is selectable', () {
    for (final b in Brightness.values) {
      final colors = kazumiScheme(defaultThemeSeed, b);
      expect(colors.getContrast(), greaterThan(4.5));
      expect(kazumiScheme(Colors.green, b).primary, isNot(colors.primary));
    }
    expect(themeSeeds.any((option) => option.color == Colors.green), isTrue);
  });

  testWidgets('changing panels keeps the current feature without a blur layer', (tester) async {
    final view = tester.view;
    addTearDown(view.reset);
    view.devicePixelRatio = 2.75;
    const inner = Size(2364, 1672);
    const outer = Size(1168, 1712);
    view.physicalSize = inner;
    final shows = List.generate(3, (i) => BangumiItem.fromJson({
      'id': i + 1, 'name_cn': '作品$i', 'name': 'show $i',
      'images': <String, String>{}, 'rating': {'score': 8.4},
    }));
    BangumiItem? selected;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FeaturedShows(
      shows: shows, showRating: true, onOpen: (item) => selected = item,
    ))));
    await tester.tap(find.byTooltip('下一部'));
    await tester.pumpAndSettle();
    for (final panel in [outer, inner, outer, inner]) {
      view.physicalSize = panel;
      await tester.pump();
      expect(find.byType(ImageFiltered), findsNothing);
      expect(tester.takeException(), isNull);
      expect(find.text('作品1'), findsOneWidget);
    }
    await tester.tap(find.text('查看详情'));
    expect(selected, same(shows[1]));
  });

  for (final width in [280.0, 352.0, 560.0, 736.0]) {
    testWidgets('featured posters still work at width $width', (tester) async {
      final items = List.generate(3, (i) => BangumiItem.fromJson({
        'id': i + 1, 'name_cn': '很长的作品标题测试很长的作品标题测试$i',
        'name': 'original title $i', 'date': '2026-01-01',
        'images': <String,String>{}, 'rating': {'score': 8.4},
      }));
      BangumiItem? selected;
      await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: MediaQuery(data: MediaQueryData(textScaler: TextScaler.linear(1.45)),
          child: SizedBox(width: width, child: FeaturedShows(
            shows: items, showRating: true, onOpen: (item) => selected = item))))));
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('下一部'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看详情'));
      expect(selected, same(items[1]));
      expect(tester.takeException(), isNull);
    });
  }
}

extension on ColorScheme {
  double getContrast() {
    final a = onPrimary.computeLuminance() + .05;
    final b = primary.computeLuminance() + .05;
    return a > b ? a / b : b / a;
  }
}
