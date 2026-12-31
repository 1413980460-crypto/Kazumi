import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/pages/video/video_page_layout.dart';
import 'package:kazumi/services/video_source/probe_playlist.dart';
import 'package:kazumi/services/video_source/source_probe_queue.dart';

void main() {
  Road row(List<String> eps) => Road(name: 'main',
    data: [for (int i = 0; i < eps.length; i++) '/p$i'], identifier: eps);

  test('the same episode on a different site need not have the same index', () {
    final rows = [row(['第7集', 'EP08']), row(['8'])];
    expect(matchEpisode(rows,'第 8 话'), (road:0, episode:2));
    expect(matchEpisode(rows,'08',preferredRoad:1), (road:1, episode:1));
    expect(matchEpisode(rows,'第 9 集'),isNull);
  });

  test('do not transfer position for ambiguous or malformed labels', () {
    expect(matchEpisode([row(['1','01'])],'第1集'), isNull);
    expect(matchEpisode([row(['SP01'])],'第1集'), isNull);
    expect(matchEpisode([row(['第1集'])..data.clear()],'1'), isNull);
    expect(matchEpisode([row([''])],' '), isNull);
  });

  test('playlist is bound to the plugin and measured page, with defensive copies', () {
    final p = Object();
    final row1 = row(['1','2']);
    final cached = ProbePlaylist([row1],p,2,0);
    row1.data.clear();
    const base = 'https://example.org/';
    const page = 'https://example.org/p1';
    expect(cached.reuse(Object(),base,page), isNull);
    expect(cached.reuse(p,base,null),isNull);
    expect(cached.reuse(p,base,'https://example.org/p0'),isNull);
    expect(cached.reuse(p,'https://other.example/',page),isNull);
    cached.reuse(p,base,page)!.first.identifier.clear();
    expect(cached.reuse(p,base,page)!.first.identifier, ['1','2']);
  });

  test('ranking ignores cancelled probes and absent episodes', () {
    final health=SourceHealth();
    const elapsed=Duration(seconds:1);
    const failure=ProbeState(ProbePhase.failed);
    health.record('a',const ProbeState(ProbePhase.stopped));
    health.record('a',const ProbeState(ProbePhase.failed, problem:'未匹配本集'));
    expect(health.score('a',elapsed),health.score('b',elapsed));
    health.record('a',failure);
    health.record('a',failure);
    expect(health.score('a',elapsed),greaterThan(health.score('b',elapsed)));
    expect(health.summary('a'),contains('连续 2 次失败'));
    for(int i=0;i<10;i++){
      health.record('a',const ProbeState(ProbePhase.ready,elapsed:elapsed));
    }
    expect(health.summary('a'),contains('10/10'));
    expect(health.score('a',elapsed),health.score('b',elapsed));
  });

  test('only a horizontal half-open hinge separates the tabletop', () {
    const size=Size(860,608);
    const line=Rect.fromLTRB(0,301,860,307);
    ui.DisplayFeature hint(Rect r, {bool flat=false}) => ui.DisplayFeature(bounds:r,
      type:ui.DisplayFeatureType.hinge,
      state:flat?ui.DisplayFeatureState.postureFlat:ui.DisplayFeatureState.postureHalfOpened);
    expect(horizontalFold(size,[hint(line)]),line);
    expect(horizontalFold(size,[hint(line,flat:true)]),isNull);
    expect(horizontalFold(size,[hint(const Rect.fromLTRB(428,0,432,608))]),isNull);
    expect(horizontalFold(size,[hint(const Rect.fromLTRB(0,30,860,32))]),isNull);
  });

  testWidgets('open fold places tabs beside video and preserves the surface on rotation', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio=1;
    final surface=GlobalKey();
    const tabs=ValueKey('episodes');
    Widget app({bool fullscreen=false,bool pip=false,bool? tabletop}) => MaterialApp(
      theme:ThemeData(platform: TargetPlatform.android),
      home:VideoPageLayout(fullscreen:fullscreen,isPip:pip,
          playerBuilder:(_, layout)=>SizedBox.expand(key:surface),
          tabs:const SizedBox.expand(key:tabs),
          details:const Text('details'),
          tabletop:tabletop,tabletopControls:const Text('controls'),
          sidePanel:const Text('overlaid')));
    tester.view.physicalSize=const Size(860,608);
    await tester.pumpWidget(app());
    final original=surface.currentContext;
    expect(find.text('details'),findsOneWidget);
    expect(find.text('overlaid'),findsNothing);
    expect(tester.getRect(find.byKey(surface)).right,tester.getRect(find.byKey(tabs)).left);
    await tester.pumpWidget(app(tabletop:true));
    expect(find.text('controls'),findsOneWidget);
    expect(tester.getRect(find.byKey(surface)).right,860);
    expect(tester.getRect(find.byKey(surface)).bottom,lessThan(304));
    expect(tester.getRect(find.byKey(tabs)).top,greaterThan(304));
    expect(surface.currentContext,same(original));
    await tester.pumpWidget(app());
    for(final size in [const Size(608,860),const Size(390,840)]) {
      tester.view.physicalSize=size;
      await tester.pumpAndSettle();
      expect(surface.currentContext,same(original));
      expect(tester.getRect(find.byKey(surface)).bottom,tester.getRect(find.byKey(tabs)).top);
    }
    tester.view.physicalSize=const Size(860,608);
    await tester.pumpWidget(app(fullscreen:true));
    expect(find.byKey(tabs),findsNothing);
    expect(find.text('overlaid'),findsOneWidget);
    await tester.pumpWidget(app(pip:true));
    expect(find.text('overlaid'),findsNothing);
    expect(find.text('details'),findsNothing);
    expect(tester.takeException(),isNull);
  });
}
