import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:kazumi/pages/player/player_controller.dart';
import 'package:screen_brightness_platform_interface/screen_brightness_platform_interface.dart';

class FoldControls extends StatefulWidget {
  const FoldControls({super.key,required this.player,required this.onExit, required this.title});
  final PlayerController player;
  final VoidCallback onExit;
  final String title;

  @override
  State<FoldControls> createState()=>_FoldControlsState();
}

class _FoldControlsState extends State<FoldControls> {
  double? _drag;

  Future<void> _brightness(double value) async {
    try {
      await ScreenBrightnessPlatform.instance.setApplicationScreenBrightness(value);
      if (mounted) widget.player.panel.brightness = value;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content:Text('设备暂不支持设置应用亮度')));
      }
    }
  }

  String _time(int s) => '${s~/60}:${(s%60).toString().padLeft(2,"0")}';

  @override
  Widget build(BuildContext context) {
    final player=widget.player;
    final p=player.playback;
    final theme=Theme.of(context);
    return SingleChildScrollView(primary:false,
      padding:const EdgeInsets.symmetric(horizontal:18,vertical:8),
      child:Column(mainAxisSize:MainAxisSize.min,children:[
        Row(children:[
          Expanded(child:Text(widget.title,overflow:TextOverflow.ellipsis,maxLines:1,
            style:theme.textTheme.titleMedium?.copyWith(fontWeight:FontWeight.bold))),
          IconButton(tooltip:'退出悬停',onPressed:widget.onExit,icon:const Icon(Icons.close_fullscreen_rounded,size:19))
        ]),
        StreamBuilder<Duration>(stream:p.positionStream,builder:(context,snap){
          final length=p.playerDuration.inSeconds;
          final pos=(_drag ?? (snap.data ?? p.playerPosition).inSeconds.toDouble())
              .clamp(0.0,length>0? length.toDouble() : 1.0);
          return Row(children:[
            Text(_time(pos.toInt()),style:theme.textTheme.labelMedium),
            Expanded(child:Slider(
              value:pos,max:length>0?length.toDouble():1,
              onChanged:length>0?(v)=>setState(()=>_drag=v):null,
              onChangeEnd:(v){setState(()=>_drag=null);player.seek(Duration(seconds:v.round()));},
            )),
            Text(_time(length),style:theme.textTheme.labelMedium),
          ]);
        }),
        Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          IconButton(tooltip:'后退 10 秒',onPressed:()=>player.seekBy(const Duration(seconds:-10)),icon:const Icon(Icons.replay_10_rounded)),
          const SizedBox(width:20),
          Observer(builder:(_)=>IconButton.filled(tooltip:p.playing?'暂停':'播放',
              onPressed:player.playOrPause,icon:Icon(p.playing ? Icons.pause_rounded:Icons.play_arrow_rounded))),
          const SizedBox(width:20),
          IconButton(tooltip:'前进 10 秒',onPressed:()=>player.seekBy(const Duration(seconds:10)),icon:const Icon(Icons.forward_10_rounded)),
        ]),
        const SizedBox(height:6),
        Observer(builder:(_)=>Row(children:[
          const Icon(Icons.brightness_6_outlined,size:19,semanticLabel:'亮度'),
          Expanded(child:Slider(value:player.panel.brightness.clamp(0.0,1.0),onChanged:_brightness)),
          const Icon(Icons.volume_up_rounded,size:19,semanticLabel:'音量'),
          Expanded(child:Slider(value:p.volume.clamp(0.0,100.0),max:100,onChanged:player.setVolume)),
        ])),
      ]));
  }
}
