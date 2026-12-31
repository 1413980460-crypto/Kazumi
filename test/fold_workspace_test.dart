import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/pages/history/history_list_view.dart';
import 'package:kazumi/pages/info/fold_info_layout.dart';
import 'package:kazumi/pages/info/source_sheet.dart';
import 'package:kazumi/pages/popular/resume_shelf.dart';
import 'package:kazumi/pages/settings/settings_page.dart';

BangumiItem show(int id) => BangumiItem.fromJson({
  'id':id, 'name_cn':'很长的测试标题 测试占位 $id','name':'Title $id',
  'date':'2026-01-05','images':<String,String>{},'rating':{'score':8.4},
});
History history(int id, int seconds) {
  final entry=History(show(id),1,'demo',DateTime.now(),'/s/$id','第01集');
  entry.progresses[1]=Progress(1,0,seconds*1000);
  return entry;
}

void main() {
  Future<void> open(WidgetTester tester, Widget content,{double w=860,double h=608,double scale=1}) async {
    tester.view.devicePixelRatio=1;
    tester.view.physicalSize=Size(w,h);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(theme:ThemeData(platform:TargetPlatform.android),
      home:MediaQuery(data:MediaQueryData(size:Size(w,h),textScaler:TextScaler.linear(scale)),
        child:Scaffold(body:content))));
    await tester.pumpAndSettle();
  }

  test('resume excludes private and unwatched shows, taking one per title',() {
    final first=history(1,80);
    final entries=[first,history(1,3),history(2,0),history(3,10)];
    expect(recentShows(entries,hidden:true),isEmpty);
    expect(recentShows(entries,hidden:false),[first,entries.last]);
    expect(recentShows(List.generate(10,(i)=>history(i,10)),hidden:false),hasLength(6));
  });
  testWidgets('history pairs same-day entries with an odd final row', (tester) async {
    await open(tester,HistoryListView(entries:[for(var i=1;i<=3;i++) history(i,40)],
        itemBuilder:(item,_)=>SizedBox(height:82,child:Text('entry${item.bangumiItem.id}'))));
    expect(find.text('今天'),findsOneWidget);
    final positions=[for(var i=1;i<=3;i++) tester.getTopLeft(find.text('entry$i'))];
    expect(positions.map((e)=>e.dy).toSet(),hasLength(2));
    expect(positions.map((e)=>e.dx).toSet(),hasLength(2));
    expect(tester.takeException(),isNull);
  });
  testWidgets('resume shelf large type keeps the title and progress legible',(tester) async {
    await open(tester,ResumeShelf(entries:[history(1,83)]),w:392,h:824,scale:1.6);
    expect(find.textContaining('1:23'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
  testWidgets('settings find playback and appearance by keywords',(tester) async {
    String? picked;
    await open(tester,SettingsSearchButton(onSelect:(path)=>picked=path));
    for(final item in {'测速':'播放','OLED':'外观','描边':'弹幕'}.entries) {
      await tester.tap(find.byTooltip('搜索设置'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField),item.key);
      await tester.pumpAndSettle();
      await tester.tap(find.text(item.value));
      await tester.pumpAndSettle();
      expect(picked,{'测速':'/settings/player','OLED':'/settings/theme','描边':'/settings/danmaku'}[item.key]);
    }
  });

  for(final size in [const Size(608,860),const Size(860,608)]) {
    testWidgets('detail and tabs both fit $size',(tester)async{
      final controller=TabController(length:2,vsync:tester);
      addTearDown(controller.dispose);
      bool started=false;
      await open(tester,FoldInfoLayout(item:show(1),controller:controller,
        tabs:const ['概览','吐槽'],actions:const Icon(Icons.more_vert),
        onPlay:()=>started=true,onBack:(){}, collect:const Text('追番'),
        body:const Text('详情'),showRating:true),w:size.width,h:size.height,scale:1.35);
      await tester.tap(find.text('开始观看'));
      expect(started,isTrue);
      expect(tester.getTopLeft(find.text('详情')).dx, greaterThan(tester.getTopRight(find.text('开始观看')).dx));
      expect(tester.takeException(),isNull);
    });
  }

  testWidgets('wide source panel returns the choice through its own route',(tester)async{
    String? choice;
    await open(tester,Builder(builder:(context)=>TextButton(
      onPressed:()async{choice=await showPlaybackSources<String>(context,
        (inner)=>Center(child:TextButton(onPressed:()=>Navigator.of(inner).pop('ok'),child:const Text('确定'))));},
      child:const Text('选源'))));
    await tester.tap(find.text('选源'));await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('确定')).dx,greaterThan(430));
    await tester.tap(find.text('确定'));await tester.pumpAndSettle();
    expect(choice,'ok');
  });
}
