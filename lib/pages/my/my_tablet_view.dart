import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/modules/my/watch_stats.dart';
import 'package:kazumi/pages/my/my_space_view.dart';

/// Use the same destinations and observations as the phone layout. Only
/// presentation changes when the Android window gains a second column.
class MyTabletView extends StatelessWidget {
  const MyTabletView({
    super.key,
    required this.stats,
    required this.ruleCount,
    required this.onOpen,
  });
  final WatchStats stats;
  final int ruleCount;
  final ValueChanged<MyDestination> onOpen;

  @override
  Widget build(BuildContext context) {
    final content = _MenuGroup(
      title: '内容管理',
      onOpen: onOpen,
      items: [
        (MyDestination.history, Icons.history_rounded, '历史记录', null),
        (
          MyDestination.downloads,
          Icons.file_download_outlined,
          '离线下载',
          stats.downloadTaskCount > 0 ? '${stats.downloadTaskCount} 集' : null,
        ),
        (MyDestination.rules, Icons.extension_outlined, '规则设置', '$ruleCount 条'),
        (MyDestination.sync, Icons.cloud_sync_outlined, '同步备份', null),
      ],
    );
    final preferences = _MenuGroup(
      title: '偏好设置',
      onOpen: onOpen,
      items: const [
        (MyDestination.theme, Icons.palette_outlined, '外观', null),
        (MyDestination.player, Icons.play_circle_outline_rounded, '播放', null),
        (MyDestination.danmaku, Icons.subtitles_outlined, '弹幕', null),
        (MyDestination.storage, Icons.storage_rounded, '存储管理', null),
      ],
    );
    return SingleChildScrollView(
      key: const PageStorageKey('my-tablet'),
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 24),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: LayoutBuilder(
            builder: (context, box) {
              final split =
                  box.maxWidth >= 480 && MediaQuery.textScalerOf(context).scale(14) <= 23;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StatsStrip(stats: stats, split: split),
                  const SizedBox(height: 20),
                  if (split)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: content),
                        const SizedBox(width: 16),
                        Expanded(child: preferences),
                      ],
                    )
                  else ...[
                    content,
                    const SizedBox(height: 16),
                    preferences,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StatsStrip extends StatelessWidget {
  const _StatsStrip({required this.stats, required this.split});
  final WatchStats stats;
  final bool split;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final totals = Row(
      children: [
        Expanded(child: _Total('看过番剧', stats.watchedBangumiCount, '部')),
        Expanded(child: _Total('观看集数', stats.watchedEpisodeCount, '集')),
      ],
    );
    final week = _WeekBars(week: stats.week);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(17),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              colors.primary.withValues(alpha: .115),
              colors.surfaceContainerLow,
            ),
            colors.surfaceContainerLow,
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
        child: split
            ? Row(
                children: [
                  Expanded(flex: 5, child: totals),
                  Container(
                    width: 1,
                    height: 56,
                    color: colors.outlineVariant.withValues(alpha: .55),
                  ),
                  const SizedBox(width: 22),
                  Expanded(flex: 6, child: week),
                ],
              )
            : Column(children: [totals, const SizedBox(height: 16), week]),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.count, this.unit);
  final String label;
  final int count;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant)),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              text: '$count',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
              ),
              children: [
                TextSpan(
                  text: '  $unit',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WeekBars extends StatelessWidget {
  const _WeekBars({required this.week});
  final List<WatchedDay> week;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final maxCount = week.fold(1, (n, day) => math.max(n, day.episodes));
    final count = week.fold(0, (n, day) => n + day.episodes);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '近 7 天 · $count 集',
          style: TextStyle(
            fontSize: 12,
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final day in week)
              Expanded(
                child: Semantics(
                  label: '${day.date.month}月${day.date.day}日，${day.episodes} 集',
                  excludeSemantics: true,
                  child: Tooltip(
                    message: '${day.date.month}月${day.date.day}日 · ${day.episodes} 集',
                    child: Column(
                      children: [
                        Container(
                          width: 13,
                          height: 3 + 31 * day.episodes / maxCount,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(5),
                            color: day.episodes == 0
                                ? colors.outlineVariant
                                : colors.primary,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          day == week.last ? '今' : '一二三四五六日'[day.date.weekday - 1],
                          style: TextStyle(
                            fontSize: 11,
                            color: day == week.last
                                ? colors.primary
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _MenuGroup extends StatelessWidget {
  const _MenuGroup({required this.title, required this.items, required this.onOpen});
  final String title;
  final List<(MyDestination, IconData, String, String?)> items;
  final ValueChanged<MyDestination> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 10),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        Material(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (final (destination, icon, label, detail) in items) ...[
                if (destination != items.first.$1)
                  Divider(
                    height: 1,
                    indent: 62,
                    endIndent: 16,
                    color: colors.outlineVariant.withValues(alpha: .38),
                  ),
                InkWell(
                  onTap: () => onOpen(destination),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(icon, size: 18, color: colors.primary),
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Text(
                              label,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          if (detail != null)
                            Padding(
                              padding: const EdgeInsets.only(left: 6, right: 6),
                              child: Text(
                                detail,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 17,
                            color: colors.onSurfaceVariant.withValues(alpha: .72),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
