import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';

/// Uses only artwork and metadata from the existing trend response.
class FeaturedShows extends StatefulWidget {
  const FeaturedShows({super.key, required this.shows, required this.showRating, required this.onOpen});
  static double heightFor(BuildContext context, double width) =>
      (width * .28).clamp(184.0, 256.0) +
      (MediaQuery.textScalerOf(context).scale(24) - 24).clamp(0.0, 32.0);

  final List<BangumiItem> shows;
  final bool showRating;
  final ValueChanged<BangumiItem> onOpen;

  @override
  State<FeaturedShows> createState() => _FeaturedShowsState();
}

class _FeaturedShowsState extends State<FeaturedShows> {
  int _position = 0;
  double _drag = 0;

  void _turn(int by) {
    if (widget.shows.isEmpty) return;
    setState(() => _position = (_position + by) % widget.shows.length);
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.shows;
    if (list.isEmpty) return const SizedBox.shrink();
    final index = _position % list.length;
    final item = list[index];
    final accent = Theme.of(context).colorScheme.primary;
    final highlight = Color.lerp(accent, Colors.white, accent.computeLuminance() < .33 ? .53 : .06)!;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = reduced ? Duration.zero : const Duration(milliseconds: 260);
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      final wide = width >= 530;
      final h = FeaturedShows.heightFor(context, width);
      final pad = wide ? 26.0 : 16.0;
      final deckWidth = width * (wide ? .465 : .417);
      final coverW = math.min(h * .60, deckWidth * (wide ? .42 : .77));
      final coverH = coverW * 1.46;
      final spread = math.min(coverW * .84, (deckWidth - coverW) * .48);
      final left = width - deckWidth / 2 - coverW / 2 - (wide ? 18 : 9);
      final current = <Widget>[];
      for (final offset in [if (list.length > 2) -1, if (list.length > 1) 1, 0]) {
        final other = (index + offset) % list.length;
        final subject = list[other];
        final center = offset == 0;
        final poster = _Cover(
          item: subject, width: coverW, height: coverH,
          onTap: () => center ? widget.onOpen(item) : _turn(offset),
        );
        current.add(Positioned(
          left: left + offset * spread, top: (h - coverH) / 2 + (center ? 0 : 4),
          child: Transform.rotate(
            angle: offset * (wide ? .16 : .115),
            child: Transform.scale(
              scale: center ? 1 : .84,
              child: center ? poster : ColorFiltered(
                colorFilter: const ColorFilter.mode(Color(0x32000000), BlendMode.srcATop),
                child: poster,
              ),
            ),
          ),
        ));
      }
      return Semantics(
        container: true,
        onIncrease: list.length > 1 ? () => _turn(1) : null,
        onDecrease: list.length > 1 ? () => _turn(-1) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _drag = 0,
          onHorizontalDragUpdate: (details) => _drag += details.delta.dx,
          onHorizontalDragEnd: (details) {
            final motion = details.primaryVelocity ?? 0;
            if (motion.abs() > 220 || _drag.abs() > 36) {
              _turn((motion.abs() > 220 ? motion : _drag) < 0 ? 1 : -1);
            }
          },
          child: Container(
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(wide ? 20 : 17),
              color: const Color(0xff262530),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(wide ? 20 : 17),
              border: Border.all(color: const Color(0x18ffffff), width: .7),
            ),
            clipBehavior: Clip.antiAlias,
            child: AnimatedSwitcher(
              duration: duration,
              switchInCurve: Curves.easeOutCubic,
              child: Stack(
                key: ValueKey(item.id),
                fit: StackFit.expand,
                children: [
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.topRight,
                    colors: [Color(0xff191923), Color(0xff282530), Color(0xff523740)],
                    stops: [0, .52, 1],
                  ))),
                  ...current,
                  Positioned(
                    top: wide ? 19 : 14, bottom: wide ? 17 : 10, left: pad,
                    right: deckWidth + (wide ? 24 : 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(Icons.auto_awesome_rounded, size: 15, color: highlight),
                        const SizedBox(width: 6),
                        Flexible(child: Text('人气精选', maxLines: 1, style: TextStyle(
                            fontSize: 12, color: highlight, fontWeight: FontWeight.w700, letterSpacing: 1.4))),
                        const SizedBox(width: 12),
                        for (var i = 0; i < list.length; i++)
                          Container(width: i == index ? 16 : 4, height: 4,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(color: i == index ? highlight : Colors.white38,
                              borderRadius: BorderRadius.circular(3))),
                      ]),
                      Expanded(child: GestureDetector(
                        onTap: () => widget.onOpen(item),
                        behavior: HitTestBehavior.opaque,
                        child: _Caption(item: item, wide: wide, showRating: widget.showRating),
                      )),
                      Row(children: [
                        Flexible(child: SizedBox(height: 40,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: highlight, foregroundColor: const Color(0xff231619),
                              padding: EdgeInsets.symmetric(horizontal: wide ? 18 : 12)),
                            onPressed: () => widget.onOpen(item),
                            child: const Row(mainAxisSize: MainAxisSize.min, children: [
                              Flexible(child: Text('查看详情', style: TextStyle(fontWeight: FontWeight.w700),
                                  maxLines: 1, overflow: TextOverflow.ellipsis)),
                              SizedBox(width: 5),
                              Icon(Icons.arrow_forward_rounded, size: 17),
                            ]),
                          ),
                        )),
                        if (list.length > 1) ...[
                          SizedBox(width: wide ? 16 : 2),
                          if (wide) _arrow(-1),
                          _arrow(1),
                        ]
                      ]),
                    ]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Widget _arrow(int direction) => IconButton(
    onPressed: () => _turn(direction),
    tooltip: direction > 0 ? '下一部' : '上一部',
    icon: DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle,
          border: Border.all(color: Colors.white24, width: .8)),
      child: Padding(padding: const EdgeInsets.all(5),
        child: Icon(direction > 0 ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
            size: 21, color: Colors.white)),
    ),
  );
}

class _Caption extends StatelessWidget {
  const _Caption({required this.item, required this.wide, required this.showRating});
  final BangumiItem item;
  final bool wide;
  final bool showRating;

  @override
  Widget build(BuildContext context) {
    final name = item.nameCn.isEmpty ? item.name : item.nameCn;
    final alt = item.name != name ? item.name : '';
    final year = RegExp(r'^[12][0-9]{3}').firstMatch(item.airDate)?.group(0);
    final tags = [
      if (year != null) '$year年',
      ...item.metaTags.where((s) => s.isNotEmpty && s.length < 9).take(2),
    ];
    final rating = showRating && item.ratingScore > 0;
    return LayoutBuilder(builder: (context, box) {
      final meta = rating || tags.isNotEmpty;
      final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.22);
      final fs = wide ? 28.0 : 21.0;
      final lines = (box.maxHeight - (meta ? 24 : 0)) >= 2.4 * scale.scale(fs) ? 2 : 1;
      final subtitle = alt.isNotEmpty && (!meta || (wide && box.maxHeight > 120 && name.length < 11));
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(child: Text(name, maxLines: subtitle && meta ? 1 : lines,
            overflow: TextOverflow.ellipsis, textScaler: scale,
            style: TextStyle(color: Colors.white, fontSize: fs, height: 1.17,
                fontWeight: FontWeight.w800, letterSpacing: -.55))),
          if (subtitle) Padding(padding: const EdgeInsets.only(top: 5),
              child: Text(alt, overflow: TextOverflow.ellipsis, maxLines: 1,
                textScaler: scale, style: const TextStyle(color: Colors.white70, fontSize: 12))),
          if (meta) Padding(padding: const EdgeInsets.only(top: 7),
            child: Row(children: [
              if (rating) ...[
                const Icon(Icons.star_rounded, size: 16, color: Color(0xffffc674)),
                const SizedBox(width: 3),
                Text(item.ratingScore.toStringAsFixed(1),
                  textScaler: scale, style: const TextStyle(fontSize: 13, height: 1.15,
                      color: Color(0xffffd093), fontWeight: FontWeight.w700)),
                const SizedBox(width: 11),
              ],
              Flexible(child: Text(tags.join('  ·  '), maxLines: 1, textScaler: scale,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xffdedce3), height: 1.15, fontSize: 12))),
            ])),
        ],
      );
    });
  }
}

class _Cover extends StatelessWidget {
  const _Cover({required this.item, required this.width, required this.height, required this.onTap});
  final BangumiItem item;
  final double width, height;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: item.nameCn.isEmpty ? item.name : item.nameCn,
      button: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            boxShadow: const [BoxShadow(color: Color(0x66050910), offset: Offset(0, 7), blurRadius: 16)],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: Colors.white30, width: .7),
          ),
          child: NetworkImgLayer(src: item.images['large'], width: width,
              height: height, borderRadius: BorderRadius.circular(11)),
        ),
      ),
    );
  }
}
