part of 'collect_library_view.dart';

class _CollectCategories extends StatelessWidget {
  const _CollectCategories({
    required this.controller,
    required this.selected,
    required this.count,
    this.dense = false,
  });

  final TabController controller;
  final ValueListenable<CollectType?> selected;
  final int Function(CollectType?) count;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // Each lerped weight is a new font instance, so TabBar animates only the
    // color and the selected label turns bold once per category change.
    final labelStyle =
        theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500);
    return TabBar(
      key: const PageStorageKey('collect-filter-strip'),
      controller: controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      dividerHeight: 0,
      indicatorSize: TabBarIndicatorSize.tab,
      indicatorPadding: EdgeInsets.symmetric(horizontal: 2, vertical: dense ? 7 : 0),
      indicator: BoxDecoration(
        color: dense ? colors.primary.withValues(alpha: .14) : colors.primary,
        borderRadius: BorderRadius.circular(dense ? 10 : 24),
      ),
      indicatorAnimation: TabIndicatorAnimation.elastic,
      labelColor: dense ? colors.primary : colors.onPrimary,
      unselectedLabelColor: colors.onSurfaceVariant,
      labelStyle: labelStyle,
      unselectedLabelStyle: labelStyle,
      labelPadding: const EdgeInsets.symmetric(horizontal: 2),
      splashFactory: NoSplash.splashFactory,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      tabs: [
        for (final type in _collectCategories)
          Tab(
            height: 48,
            child: Semantics(
              label: '${type?.label ?? '全部'}，${count(type)} 部',
              excludeSemantics: true,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: dense ? 48 : 64),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: dense ? 12 : 16),
                  child: ValueListenableBuilder(
                    valueListenable: selected,
                    builder: (context, value, _) => Text(
                      type?.label ?? '全部',
                      textAlign: TextAlign.center,
                      style: value == type
                          ? const TextStyle(fontWeight: FontWeight.w700)
                          : null,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _CollectLayoutSwitch extends StatelessWidget {
  const _CollectLayoutSwitch({required this.value, required this.onChanged, this.dense = false});
  final bool dense;

  final CollectLayout value;
  final ValueChanged<CollectLayout> onChanged;

  @override
  Widget build(BuildContext context) {
    if (dense) {
      final colors = Theme.of(context).colorScheme;
      return Row(mainAxisSize: MainAxisSize.min, children: [
        for (final item in [CollectLayout.cards, CollectLayout.list])
          Semantics(
            selected: item == value,
            child: IconButton(
              tooltip: '${item.label}布局',
              onPressed: () => onChanged(item),
              icon: Container(
                width: 32, height: 32,
                decoration: BoxDecoration(
                  color: item == value ? colors.primary.withValues(alpha: .14) : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(item == CollectLayout.list ? Icons.view_list_rounded : Icons.grid_view_rounded,
                  size: 18, color: item == value ? colors.primary : colors.onSurfaceVariant),
              ),
            ),
          ),
      ]);
    }
    return ConnectedButtonGroup<CollectLayout>(
      expanded: false,
      segments: [
        for (final layout in [CollectLayout.cards, CollectLayout.list])
          ButtonSegment(
            value: layout,
            tooltip: '${layout.label}布局',
            icon: Icon(layout == CollectLayout.list
                ? Icons.view_list_rounded
                : Icons.grid_view_rounded),
          ),
      ],
      selected: value,
      onSelected: onChanged,
    );
  }
}

class _CollectSortMenu extends StatelessWidget {
  const _CollectSortMenu({
    required this.value,
    required this.showLabel,
    required this.onChanged,
  });

  final CollectSort value;
  final bool showLabel;
  final ValueChanged<CollectSort> onChanged;

  @override
  Widget build(BuildContext context) {
    return KazumiMenuButton(
      menuChildren: [
        for (final sort in CollectSort.values)
          KazumiMenuItem(
            selected: value == sort,
            onPressed: () => onChanged(sort),
            label: sort.label,
          ),
      ],
      builder: (context, toggle) {
        return Tooltip(
          message: '排序：${value.label}',
          child: showLabel
              ? TextButton.icon(
                  onPressed: toggle,
                  style: TextButton.styleFrom(
                    foregroundColor:
                        Theme.of(context).colorScheme.onSurfaceVariant,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: Icon(Icons.sort_rounded, size: useTabletLayout(context) ? 17 : 20),
                  label: Text(value.label),
                )
              : IconButton(
                  onPressed: toggle,
                  icon: Icon(Icons.sort_rounded, size: useTabletLayout(context) ? 18 : null),
                ),
        );
      },
    );
  }
}
