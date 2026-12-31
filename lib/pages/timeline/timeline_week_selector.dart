part of 'timeline_page.dart';

class _TimelineWeekSelector extends StatelessWidget {
  const _TimelineWeekSelector({
    required this.counts,
    this.todayIndex,
    this.isLoading = false,
    this.dense = false,
  });

  final List<int> counts;
  final int? todayIndex;
  final bool isLoading;
  final bool dense;

  static const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

  static double heightFor(TextScaler scaler, {bool dense = false}) => dense
      ? (scaler.scale(20) + 20).clamp(48.0, double.infinity)
      : 40 + scaler.scale(20) + scaler.scale(16);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final minTabWidth = dense ? (scaler.scale(14) * 3.7 + 16).clamp(64.0, double.infinity) : (scaler.scale(14) * 2 + 16).clamp(48.0, 112.0);
      final scrollable = constraints.maxWidth - 8 < minTabWidth * 7;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(dense ? 14 : 28),
        ),
        child: Padding(
          padding: EdgeInsets.all(dense ? 0 : 4),
          child: TabBar(
            isScrollable: scrollable,
            tabAlignment: scrollable ? TabAlignment.start : TabAlignment.fill,
            dividerHeight: 0,
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorPadding: dense ? const EdgeInsets.symmetric(vertical: 5, horizontal: 5) : EdgeInsets.zero,
            indicator: BoxDecoration(
              color: colors.primary,
              borderRadius: BorderRadius.circular(dense ? 10 : 24),
            ),
            indicatorAnimation: TabIndicatorAnimation.elastic,
            labelColor: colors.onPrimary,
            unselectedLabelColor: colors.onSurfaceVariant,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            labelStyle: theme.textTheme.labelLarge
                ?.copyWith(fontWeight: FontWeight.w700),
            overlayColor: WidgetStateProperty.resolveWith((states) =>
                states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.focused)
                    ? colors.primary.withValues(alpha: .08)
                    : null),
            splashBorderRadius: BorderRadius.circular(dense ? 10 : 24),
            tabs: [
              for (var day = 0; day < 7; day++)
                Tab(
                  height: heightFor(scaler, dense: dense) - (dense ? 0 : 8),
                  child: Semantics(
                    label: '星期${_weekdays[day]}'
                        '${day == todayIndex ? '，今天' : ''}'
                        '${isLoading ? '，加载中' : '，${counts[day]}部'}',
                    excludeSemantics: true,
                    child: SizedBox(
                      width: scrollable ? minTabWidth : null,
                      child: dense
                        ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text(day == todayIndex ? '今天' : '周${_weekdays[day]}'),
                            const SizedBox(width: 6),
                            Text(isLoading ? '—' : '${counts[day]}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
                          ])
                        : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(day == todayIndex ? '今天' : '周${_weekdays[day]}'),
                          const SizedBox(height: 4),
                          Text(
                            isLoading ? '—' : '${counts[day]}',
                            style: TextStyle(
                              fontSize: theme.textTheme.labelSmall?.fontSize,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
  }
}
