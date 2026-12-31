import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/modules/history/history_module.dart';
import 'package:kazumi/services/player/history_playback_service.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart' show RuleCancelToken;

/// The history repository already sorts newest first.
List<History> recentShows(Iterable<History> history, {required bool hidden}) {
  if (hidden) return const [];
  final seen = <int>{};
  return history.where((item) =>
      item.lastWatchEpisode > 0 &&
      (item.progresses[item.lastWatchEpisode]?.progress.inSeconds ?? 0) > 0 &&
      seen.add(item.bangumiItem.id)).take(6).toList();
}

class ResumeShelf extends StatefulWidget {
  const ResumeShelf({super.key,required this.entries});
  final List<History> entries;

  static double heightFor(BuildContext context) =>
      66 + MediaQuery.textScalerOf(context).clamp(maxScaleFactor:1.5).scale(48);

  @override
  State<ResumeShelf> createState() => _ResumeShelfState();
}

class _ResumeShelfState extends State<ResumeShelf> with KazumiDialogOwner {
  Future<void> _play(History item) async {
    if (dialogs.isRunning) return;
    final cancel=RuleCancelToken();
    await dialogs.run((task) async {
      final result=await task.loading(
        message:'正在恢复进度',barrierDismissible:true,
        onCancel:cancel.cancel,action:()=>inject<HistoryPlaybackService>().open(item,cancelToken:cancel));
      switch(result) {
        case HistoryPlaybackReady(:final args):
          task.withContext((ctx)=>ctx.pushNamed('/video/', arguments:args));
        case HistoryPlaybackUnavailable(:final reason):
          KazumiDialog.showToast(message:reason);
      }
    },errorMessage:'暂时无法继续播放，请稍后重试');
  }

  @override
  Widget build(BuildContext context) {
    final theme=Theme.of(context);
    final colors=theme.colorScheme;
    return SizedBox(height:ResumeShelf.heightFor(context),child:MediaQuery.withClampedTextScaling(
      maxScaleFactor:1.5,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Padding(padding:const EdgeInsets.only(top:8,bottom:7),child:Text('继续观看',
          style:theme.textTheme.titleSmall?.copyWith(fontWeight:FontWeight.bold))),
        Expanded(child:ListView.separated(
          key:const PageStorageKey('home-resume'),
          scrollDirection:Axis.horizontal,
          itemCount:widget.entries.length,
          separatorBuilder:(_,_)=>const SizedBox(width:10),
          itemBuilder:(context,index){
            final entry=widget.entries[index];
            final item=entry.bangumiItem;
            final pos=entry.progresses[entry.lastWatchEpisode]!.progress;
            final time='${pos.inMinutes}:${(pos.inSeconds%60).toString().padLeft(2,"0")}';
            final name=item.nameCn.isEmpty?item.name:item.nameCn;
            final episode=entry.lastWatchEpisodeName.isEmpty ?
              '第 ${entry.lastWatchEpisode} 集' : entry.lastWatchEpisodeName;
            return SizedBox(width:256,child:Material(
              color:colors.surfaceContainer,
              borderRadius:BorderRadius.circular(15),
              clipBehavior:Clip.antiAlias,
              child:InkWell(onTap:()=>_play(entry),
                onLongPress:()=>context.pushNamed('/info/',arguments:item),
                child:Row(children:[
                  const SizedBox(width:7),
                  ClipRRect(borderRadius:BorderRadius.circular(9),
                    child:NetworkImgLayer(src:item.images['medium']??item.images['large']??'',width:40,height:54)),
                  const SizedBox(width:10),
                  Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text(name, maxLines:1,overflow:TextOverflow.ellipsis,style:theme.textTheme.labelLarge),
                    const SizedBox(height:3),
                    Text('$episode · $time',maxLines:1,overflow:TextOverflow.ellipsis,
                      style:theme.textTheme.labelMedium?.copyWith(color:colors.onSurfaceVariant)),
                  ])),
                  Icon(Icons.play_arrow_rounded,color:colors.primary),
                  const SizedBox(width:8),
                ]),
              )));
          })),
        const SizedBox(height:6),
      ])));
  }
}
