import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';

class BangumiCardV extends StatelessWidget {
  const BangumiCardV({super.key, required this.bangumiItem, this.showRating = true});

  final BangumiItem bangumiItem;
  final bool showRating;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final title = bangumiItem.nameCn.isEmpty ? bangumiItem.name : bangumiItem.nameCn;
    return InkWell(
      borderRadius: BorderRadius.circular(13),
      onTap: () => context.pushNamed('/info/', arguments: bangumiItem),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 1 / 1.42,
          child: Stack(fit: StackFit.expand, children: [
            LayoutBuilder(builder: (context, constraints) => Hero(
              transitionOnUserGestures: true,
              flightShuttleBuilder: NetworkImgLayer.heroFlightShuttleBuilder,
              tag: bangumiItem.id,
              child: NetworkImgLayer(
                src: bangumiItem.images['large'],
                width: constraints.maxWidth,
                height: constraints.maxHeight,
                borderRadius: BorderRadius.circular(12),
              ),
            )),
            if (showRating && bangumiItem.ratingScore > 0)
              Positioned(right: 6, bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xd617171c),
                    borderRadius: BorderRadius.circular(7)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.star_rounded, size: 13, color: Color(0xffffc470)),
                    const SizedBox(width: 2),
                    Text(bangumiItem.ratingScore.toStringAsFixed(1),
                      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                      style: const TextStyle(color: Colors.white, fontSize: 11,
                          fontWeight: FontWeight.w700, height: 1.16)),
                  ]),
                )),
          ]),
        ),
        const SizedBox(height: 8),
        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis,
          textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3),
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13,
              color: colors.onSurface, height: 1.35)),
      ]),
    );
  }
}
