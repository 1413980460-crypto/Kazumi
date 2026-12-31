import 'package:flutter/material.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/card/bangumi_rating_chart.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';

/// Use the same tab controller and scroll handles as the single-pane layout.
class FoldInfoLayout extends StatelessWidget {
  const FoldInfoLayout({
    super.key,
    required this.item,
    required this.controller,
    required this.tabs,
    required this.actions,
    required this.onPlay,
    required this.onBack,
    required this.collect,
    required this.body,
    required this.showRating,
    this.personalRating,
  });

  final BangumiItem item;
  final TabController controller;
  final List<String> tabs;
  final Widget actions;
  final VoidCallback onPlay;
  final VoidCallback onBack;
  final Widget collect;
  final Widget body;
  final bool showRating;
  final int? personalRating;

  @override
  Widget build(BuildContext context) {
    final title = item.nameCn.isEmpty ? item.name : item.nameCn;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 52,
        titleSpacing: 0,
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        leading: BackButton(onPressed: onBack),
        actions: [actions, const SizedBox(width: 12)],
      ),
      body: SafeArea(top: false, child: LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth * .34).clamp(212.0, 306.0);
        final cover = (w * .65).clamp(130.0, 187.0);
        final subtitle = [
          if (showRating && item.ratingScore > 0) '${item.ratingScore} 分',
          if (showRating && item.rank > 0) '#${item.rank}',
          if (item.airDate.isNotEmpty) item.airDate.split('-').first,
        ].join('   ·   ');
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: w, child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                colors: [colors.primaryContainer.withValues(alpha:.32), colors.surface]),
              border: Border(right: BorderSide(color: colors.outlineVariant.withValues(alpha: .45))),
            ),
            child: Column(children: [
              Expanded(child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(18,14,18,8),
                child: Column(children: [
                  Hero(tag: item.id, transitionOnUserGestures: true,
                    flightShuttleBuilder: NetworkImgLayer.heroFlightShuttleBuilder,
                    child: ClipRRect(borderRadius: BorderRadius.circular(16),
                      child: NetworkImgLayer(src: item.images['large'] ?? '',
                        width:cover, height:cover*1.4))),
                  if (subtitle.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(subtitle, textAlign: TextAlign.center,
                      style: theme.textTheme.labelLarge?.copyWith(color:colors.onSurfaceVariant)),
                  ),
                  if (item.name.isNotEmpty && title != item.name) Padding(
                    padding: const EdgeInsets.only(top:8),
                    child: Text(item.name, maxLines: 2, textAlign: TextAlign.center,
                      overflow:TextOverflow.ellipsis,style:theme.textTheme.bodySmall),
                  ),
                  if (showRating && item.votesCount.isNotEmpty) Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: BangumiRatingChart(bangumiItem:item, personalRating:personalRating),
                  ),
                ]),
              )),
              Padding(padding: const EdgeInsets.fromLTRB(16,8,16,14),
                child: Column(crossAxisAlignment:CrossAxisAlignment.stretch, children: [
                  FilledButtonTheme(data:FilledButtonThemeData(
                    style:FilledButton.styleFrom(backgroundColor:colors.secondaryContainer,
                      foregroundColor:colors.onSecondaryContainer)),
                    child:SizedBox(height:44, child:collect)),
                  const SizedBox(height:8),
                  FilledButton.icon(onPressed:onPlay,icon:const Icon(Icons.play_arrow_rounded),
                    label:const Text('开始观看'),style:FilledButton.styleFrom(minimumSize:const Size(0,46))),
                ])),
            ]),
          )),
          Expanded(child: LayoutBuilder(builder:(context,pane) => MediaQuery(
            data:MediaQuery.of(context).copyWith(size:pane.biggest),
            child:NestedScrollView(
              headerSliverBuilder:(context,_)=>[
                SliverOverlapAbsorber(
                  handle:NestedScrollView.sliverOverlapAbsorberHandleFor(context),
                  sliver:SliverAppBar(pinned:true,primary:false,automaticallyImplyLeading:false,
                    toolbarHeight:0,
                    bottom:TabBar(controller:controller, isScrollable:true,
                      tabAlignment:TabAlignment.start, labelPadding:const EdgeInsets.symmetric(horizontal:14),
                      tabs:[for(final name in tabs) Tab(text:name)])),
                ),
              ],
              body:body,
            ),
          ))),
        ]);
      })),
    );
  }
}
