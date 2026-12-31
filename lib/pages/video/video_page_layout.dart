import 'package:flutter/material.dart';
import 'package:kazumi/bean/widget/tablet_layout.dart';

bool useSplitPlayer(BuildContext context, Size window) =>
    useTabletLayout(context) && window.width > window.height &&
    window.width >= 760 && window.height >= 480;

typedef VideoPlayerLayout = ({bool fillsWindow, bool hasSidePanel});

/// Fullscreen fills the available window; rotation belongs to the OS.
class VideoPageLayout extends StatelessWidget {
  const VideoPageLayout({
    super.key,
    required this.fullscreen,
    required this.isPip,
    required this.playerBuilder,
    required this.tabs,
    this.sidePanel,
    this.details,
  });

  final bool fullscreen;
  final bool isPip;
  final Widget Function(BuildContext context, VideoPlayerLayout layout)
      playerBuilder;
  final Widget tabs;
  final Widget? sidePanel;
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final split = !fullscreen && !isPip && useSplitPlayer(context, constraints.biggest);
      final fillsWindow = fullscreen || isPip ||
          (!split && constraints.maxWidth > constraints.maxHeight);
      final hasSidePanel = fillsWindow && !isPip && sidePanel != null;
      return SafeArea(
        top: !fillsWindow,
        bottom: !fillsWindow,
        left: !fillsWindow,
        right: !fillsWindow,
        child: LayoutBuilder(builder: (context, bounds) {
          final pane = split ? (bounds.maxWidth * .36).clamp(284.0, 384.0) : 0.0;
          final width = bounds.maxWidth - pane;
          final height = fillsWindow ? bounds.maxHeight :
              (width * 9 / 16).clamp(0.0, bounds.maxHeight);
          // Preserve both subtrees when folding, even when a different
          // layout is selected. Recreating PlayerItem tears down its surface.
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                key: const ValueKey('video-surface'),
                left: 0, top: 0, width: width, height: height,
                child: Builder(builder: (context) => playerBuilder(context, (
                  fillsWindow: fillsWindow, hasSidePanel: hasSidePanel))),
              ),
              if (split && details != null)
                Positioned(
                  left: 0, width: width, top: height, bottom: 0,
                  child: details!,
                ),
              if (!fillsWindow)
                Positioned(
                  key: const ValueKey('video-tabs'),
                  left: split ? width : 0, top: split ? 0 : height,
                  right: 0, bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: split ? Border(left: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant)) : null,
                    ),
                    child: tabs,
                  ),
                ),
              if (hasSidePanel) sidePanel!,
            ],
          );
        }),
      );
    });
  }
}
