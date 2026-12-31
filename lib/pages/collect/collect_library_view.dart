import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/card/network_img_layer.dart';
import 'package:kazumi/bean/widget/connected_button_group.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/tablet_layout.dart';
import 'package:kazumi/bean/widget/tonal_card.dart';
import 'package:kazumi/modules/bangumi/bangumi_item.dart';
import 'package:kazumi/modules/collect/collect_layout.dart';
import 'package:kazumi/modules/collect/collect_module.dart';
import 'package:kazumi/modules/collect/collect_type.dart';
import 'package:kazumi/pages/collect/collect_library_query.dart';
import 'package:kazumi/utils/keyboard.dart';

part 'collect_library_card.dart';
part 'collect_library_controls.dart';

const _collectCategories = <CollectType?>[
  null,
  CollectType.watching,
  CollectType.planToWatch,
  CollectType.watched,
  CollectType.onHold,
  CollectType.abandoned,
];

class CollectLibraryView extends StatefulWidget {
  const CollectLibraryView({
    super.key,
    required this.entries,
    required this.showRating,
    required this.onOpen,
    this.onFindShows,
    required this.onChangeType,
    required this.canEdit,
    required this.layout,
    required this.onLayoutChanged,
    required this.ratingLabelOf,
  });

  final List<CollectedBangumi> entries;
  final String? Function(BangumiItem) ratingLabelOf;
  final bool showRating;
  final ValueChanged<BangumiItem> onOpen;
  final VoidCallback? onFindShows;
  final void Function(BangumiItem, CollectType) onChangeType;
  final bool Function(BangumiItem) canEdit;
  final CollectLayout layout;
  final ValueChanged<CollectLayout> onLayoutChanged;

  @override
  State<CollectLibraryView> createState() => _CollectLibraryViewState();
}

class _CollectLibraryViewState extends State<CollectLibraryView>
    with TickerProviderStateMixin {
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _libraryFocus = FocusNode();
  final _nestedScrollKey = GlobalKey<NestedScrollViewState>();
  late TabController _tabController;
  bool? _disableAnimations;
  PageStorageBucket _resultsStorage = PageStorageBucket();
  CollectSort _sort = CollectSort.recentlyChanged;
  String _query = '';
  bool _searchExpanded = false;

  // The tapped tab while a tap animates, otherwise the dominant page so swipes
  // update mid-gesture. Tab switches rebuild nothing but its listeners.
  final _selectedType = ValueNotifier<CollectType?>(CollectType.watching);

  @override
  void initState() {
    super.initState();
    _selectedType.addListener(_libraryFocus.requestFocus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (_disableAnimations == disableAnimations) return;
    if (_disableAnimations != null) {
      _tabController.dispose();
    }
    _disableAnimations = disableAnimations;
    _tabController = TabController(
      length: _collectCategories.length,
      initialIndex: _collectCategories.indexOf(_selectedType.value),
      animationDuration: disableAnimations ? Duration.zero : null,
      vsync: this,
    )
      ..addListener(_syncSelectedType)
      ..animation!.addListener(_syncSelectedType);
  }

  void _syncSelectedType() {
    final index = _tabController.indexIsChanging
        ? _tabController.index
        : _tabController.animation!.value
            .round()
            .clamp(0, _collectCategories.length - 1);
    _selectedType.value = _collectCategories[index];
  }

  @override
  void dispose() {
    _tabController.dispose();
    _selectedType.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _libraryFocus.dispose();
    super.dispose();
  }

  void _jumpToTop() {
    final outer = _nestedScrollKey.currentState?.outerController;
    if (outer != null && outer.hasClients) outer.jumpTo(0);
  }

  void _resetResults() {
    // Reset saved offsets for unmounted categories too.
    _resultsStorage = PageStorageBucket();
    _jumpToTop();
  }

  void _focusSearch() {
    _jumpToTop();
    setState(() => _searchExpanded = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _searchFocus.requestFocus();
    });
  }

  void _closeSearch() {
    _libraryFocus.requestFocus();
    _searchController.clear();
    setState(() {
      if (_query.isNotEmpty) _resetResults();
      _searchExpanded = false;
      _query = '';
    });
  }

  void _search(String value) {
    setState(() {
      _query = value;
      _resetResults();
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = CollectLibraryQuery(widget.entries, _query);
    final platform = Theme.of(context).platform;
    final mobile =
        platform == TargetPlatform.android || platform == TargetPlatform.iOS;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
            _focusSearch,
        const SingleActivator(LogicalKeyboardKey.escape): _closeSearch,
      },
      child: Focus(
        focusNode: _libraryFocus,
        autofocus: true,
        child: LayoutBuilder(builder: (context, constraints) {
          final tablet = useTabletLayout(context);
          final compact = constraints.maxWidth < 600;
          final paged = mobile &&
              MediaQuery.orientationOf(context) == Orientation.portrait;
          final width = constraints.maxWidth.clamp(0.0, 1560.0);
          final inset =
              (constraints.maxWidth - width) / 2 + (tablet ? 24.0 : compact ? 16.0 : 32.0);
          final contentWidth = constraints.maxWidth - inset * 2;
          final header = tablet ? _tabletHeader(query, contentWidth)
              : _header(query, compact: compact);
          return PageStorage(
            bucket: _resultsStorage,
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (notification) {
                if (notification.dragDetails != null &&
                    notification.metrics.axis == Axis.vertical &&
                    _searchFocus.hasFocus) {
                  _libraryFocus.requestFocus();
                }
                return false;
              },
              child: NestedScrollView(
                key: _nestedScrollKey,
                physics: const ClampingScrollPhysics(),
                scrollBehavior: ScrollConfiguration.of(context).copyWith(
                  overscroll: false,
                  scrollbars: false,
                ),
                headerSliverBuilder: (context, innerBoxIsScrolled) => [
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    sliver: SliverToBoxAdapter(child: header),
                  ),
                ],
                body: paged
                    ? TabBarView(
                        controller: _tabController,
                        children: [
                          for (final type in _collectCategories)
                            ValueListenableBuilder(
                              valueListenable: _selectedType,
                              builder: (context, selected, child) => HeroMode(
                                enabled: type == selected,
                                child: child!,
                              ),
                              child: _results(query, type,
                                  inset: inset, contentWidth: contentWidth),
                            ),
                        ],
                      )
                    : ValueListenableBuilder(
                        valueListenable: _selectedType,
                        builder: (context, selected, _) => _results(
                            query, selected,
                            inset: inset, contentWidth: contentWidth),
                      ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _tabletHeader(CollectLibraryQuery query, double width) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final stacked = width < 500 || scale > 1.35;
    final tabs = _CollectCategories(
      controller: _tabController, selected: _selectedType,
      count: query.count, dense: true,
    );
    final controls = [
      _CollectSortMenu(
        value: _sort, showLabel: width >= 665 && scale <= 1.15,
        onChanged: (value) => setState(() {
          _sort = value;
          _resetResults();
        }),
      ),
      IconButton(
        tooltip: _searchExpanded || _query.isNotEmpty ? '收起搜索' : '搜索收藏',
        isSelected: _searchExpanded || _query.isNotEmpty,
        selectedIcon: const Icon(Icons.search_off_rounded),
        icon: const Icon(Icons.search_rounded), iconSize: 19,
        onPressed: _searchExpanded || _query.isNotEmpty ? _closeSearch : _focusSearch,
      ),
      Container(width: 1, height: 16, color: colors.outlineVariant),
      const SizedBox(width: 4),
      _CollectLayoutSwitch(value: widget.layout, dense: true,
        onChanged: (layout) {
          if (layout != widget.layout) _resetResults();
          widget.onLayoutChanged(layout);
        }),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (stacked) tabs,
      Row(children: [
        if (!stacked) Expanded(child: tabs),
        if (stacked) Expanded(child: _countLabel(query))
        else if (width >= 640 && scale <= 1.15)
          Padding(padding: const EdgeInsets.only(right: 12), child: _countLabel(query)),
        ...controls,
      ]),
      if (_searchExpanded || _query.isNotEmpty) ...[
        const SizedBox(height: 6),
        _searchBar(),
      ],
      const SizedBox(height: 12),
    ]);
  }

  Widget _header(CollectLibraryQuery query, {required bool compact}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _CollectCategories(
                controller: _tabController,
                selected: _selectedType,
                count: query.count,
              ),
            ),
            if (!compact)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: _countLabel(query),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (!compact)
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: _searchBar(),
                  ),
                ),
              )
            else
              Expanded(child: _countLabel(query)),
            const SizedBox(width: 12),
            _CollectSortMenu(
              value: _sort,
              showLabel: !compact,
              onChanged: (value) => setState(() {
                _sort = value;
                _resetResults();
              }),
            ),
            if (compact)
              IconButton(
                tooltip: _searchExpanded ? '收起搜索' : '搜索收藏',
                isSelected: _searchExpanded,
                selectedIcon: const Icon(Icons.search_off_rounded),
                icon: const Icon(Icons.search_rounded),
                onPressed: _searchExpanded ? _closeSearch : _focusSearch,
              ),
            const SizedBox(width: 8),
            _CollectLayoutSwitch(
              value: widget.layout,
              onChanged: (layout) {
                if (layout != widget.layout) _resetResults();
                widget.onLayoutChanged(layout);
              },
            ),
          ],
        ),
        if (compact && _searchExpanded) ...[
          const SizedBox(height: 12),
          _searchBar(),
        ],
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _countLabel(CollectLibraryQuery query) => ValueListenableBuilder(
        valueListenable: _selectedType,
        builder: (context, selected, _) => Text(
          '${query.count(selected)} 部',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );

  Widget _searchBar() => Semantics(
        label: '搜索收藏',
        child: SearchBar(
          controller: _searchController,
          focusNode: _searchFocus,
          leading: Icon(Icons.search_rounded, size: useTabletLayout(context) ? 18 : 22),
          hintText: useTabletLayout(context) ? '搜索我的追番' : null,
          trailing: [
            if (_query.isNotEmpty)
              IconButton(
                tooltip: '清除搜索',
                onPressed: () {
                  _searchController.clear();
                  _search('');
                },
                icon: const Icon(Icons.close_rounded),
              ),
          ],
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStatePropertyAll(
              Theme.of(context).colorScheme.surfaceContainerLow),
          padding: const WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 16)),
          constraints: const BoxConstraints(minHeight: 48),
          onTap: reopenKeyboard,
          onChanged: _search,
          onSubmitted: (_) => _libraryFocus.requestFocus(),
        ),
      );

  Widget _results(
    CollectLibraryQuery query,
    CollectType? type, {
    required double inset,
    required double contentWidth,
  }) {
    return Builder(
      builder: (context) {
        final entries = query.results(type, _sort);
        return ScrollbarTheme(
          data: ScrollbarTheme.of(context).copyWith(crossAxisMargin: 0),
          child: CustomScrollView(
            key: PageStorageKey('collect-results-${type?.value ?? 'all'}'),
            semanticChildCount: entries.length,
            slivers: [
              if (entries.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: _emptyState(query.count(null), type: type),
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    0,
                    inset,
                    24 + MediaQuery.paddingOf(context).bottom,
                  ),
                  sliver: widget.layout == CollectLayout.cards
                      ? _grid(entries, contentWidth, type: type)
                      : _list(entries, contentWidth),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _list(List<CollectedBangumi> entries, double contentWidth) {
    const spacing = 12.0;
    final textScale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(
      1.0,
      double.infinity,
    );
    final minWidth = (useTabletLayout(context) ? 264 : 300) + 160 * (textScale - 1);
    final preferredWidth = 400 + 160 * (textScale - 1);
    final maxColumns = ((contentWidth + spacing) / (minWidth + spacing))
        .floor()
        .clamp(1, 12);
    final columns = ((contentWidth + spacing) / (preferredWidth + spacing))
        .ceil()
        .clamp(1, maxColumns);

    Widget tile(int index) => IndexedSemantics(
      index: index,
      child: _CollectListTile(
        key: ValueKey('collect-${entries[index].bangumiItem.id}'),
        entry: entries[index],
        rating: _ratingOf(entries[index].bangumiItem),
        onOpen: () => widget.onOpen(entries[index].bangumiItem),
        onChangeType: _changeTypeFor(entries[index]),
      ),
    );

    return SliverList.builder(
      itemCount: (entries.length + columns - 1) ~/ columns,
      addSemanticIndexes: false,
      itemBuilder: (context, row) {
        final first = row * columns;
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: columns == 1
              ? tile(first)
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: spacing,
                    children: [
                      for (var column = 0; column < columns; column++)
                        Expanded(
                          child: first + column < entries.length
                              ? tile(first + column)
                              : const SizedBox(),
                        ),
                    ],
                  ),
                ),
        );
      },
    );
  }

  ValueChanged<CollectType>? _changeTypeFor(CollectedBangumi entry) =>
      widget.canEdit(entry.bangumiItem)
          ? (type) => widget.onChangeType(entry.bangumiItem, type)
          : null;

  String? _ratingOf(BangumiItem item) =>
      widget.showRating ? widget.ratingLabelOf(item) : null;

  Widget _grid(
    List<CollectedBangumi> entries,
    double contentWidth, {
    required CollectType? type,
  }) {
    final portrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    final tablet = useTabletLayout(context);
    final spacing = tablet ? 12.0 : portrait ? (contentWidth < 600 ? 8.0 : 12.0) : 16.0;
    final scaler = MediaQuery.textScalerOf(context);
    final textScale = (scaler.scale(14) / 14).clamp(1.0, double.infinity);
    final minWidth = (tablet ? 126.0 : contentWidth < 600 ? 136.0 : 172.0) + 32 * (textScale - 1);
    final columns = !tablet && portrait
        ? 3
        : ((contentWidth + spacing) / (minWidth + spacing)).floor().clamp(1, tablet ? 8 : 6);
    final width = (contentWidth - spacing * (columns - 1)) / columns;
    final metrics = _CollectPosterMetrics(context, width);
    final layouts = [
      for (final entry in entries)
        metrics.layout(
          _ratingOf(entry.bangumiItem),
          type == null ? CollectType.fromValue(entry.type).label : null,
        ),
    ];
    final extent = layouts.fold<double>(
      0,
      (largest, layout) => layout.extent > largest ? layout.extent : largest,
    );
    return SliverGrid.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: spacing,
        mainAxisSpacing: portrait ? 12 : spacing,
        mainAxisExtent: extent,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) => _CollectPosterCard(
        key: ValueKey('collect-${entries[index].bangumiItem.id}'),
        entry: entries[index],
        metrics: metrics,
        layout: layouts[index],
        onOpen: () => widget.onOpen(entries[index].bangumiItem),
        onChangeType: _changeTypeFor(entries[index]),
      ),
    );
  }

  Widget _emptyState(int matchCount, {required CollectType? type}) {
    final searching = _query.trim().isNotEmpty;
    final String title;

    if (searching) {
      title = matchCount > 0 ? '当前分类没有匹配的番剧' : '没有找到匹配的番剧';
    } else if (matchCount == 0) {
      title = '还没有收藏的番剧';
    } else {
      title = switch (type) {
        CollectType.watching => '还没有在追的番剧',
        CollectType.planToWatch => '还没有想看的番剧',
        CollectType.watched => '还没有看过的番剧',
        CollectType.onHold => '没有搁置的番剧',
        CollectType.abandoned => '没有弃追的番剧',
        _ => '还没有收藏的番剧',
      };
    }
    if (useTabletLayout(context)) {
      final colors = Theme.of(context).colorScheme;
      final showAll = !searching && matchCount > 0;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(
                color: colors.primary.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(searching ? Icons.search_off_rounded : Icons.bookmarks_outlined,
                  size: 21, color: colors.primary),
            ),
            const SizedBox(height: 12),
            Semantics(liveRegion: true, header: true, child: Text(title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontSize: 15,
                fontWeight: FontWeight.w600))),
            if (searching || showAll || widget.onFindShows != null)
              TextButton.icon(
                onPressed: searching ? _closeSearch : showAll
                    ? () => _tabController.animateTo(0) : widget.onFindShows,
                icon: Icon(searching ? Icons.close_rounded : showAll
                    ? Icons.view_list_rounded : Icons.search_rounded, size: 16),
                label: Text(searching ? '清除搜索' : showAll ? '查看全部' : '搜索番剧'),
              ),
          ]),
        ),
      );
    }
    return GeneralEmptyState(
      icon: searching ? Icons.search_off_rounded : Icons.video_library_outlined,
      title: title,
    );
  }
}
