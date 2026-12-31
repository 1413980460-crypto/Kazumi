import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/widget/embedded_native_control_area.dart';
import 'package:kazumi/navigation.dart';
import 'package:kazumi/pages/menu/route_visibility.dart';
import 'package:kazumi/pages/router.dart';

class ScaffoldMenu extends StatefulWidget {
  const ScaffoldMenu({super.key, required this.location});

  final String location;

  @override
  State<ScaffoldMenu> createState() => _ScaffoldMenu();
}

class _ScaffoldMenu extends State<ScaffoldMenu> with RouteAware {
  final _outletKey = GlobalKey<RouterOutletState>();
  late int _selectedIndex = menu.indexForPath(widget.location);
  DateTime? _lastExitPromptAt;

  /// The shell sits at the bottom of the root stack and stays mounted while
  /// other pages cover it, so it publishes that state for its subtree.
  bool _isCovered = false;

  @override
  void didUpdateWidget(covariant ScaffoldMenu oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _selectedIndex = menu.indexForPath(widget.location);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<void>) {
      rootRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    rootRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPushNext() => _setCovered(true);

  @override
  void didPopNext() => _setCovered(false);

  void _setCovered(bool value) {
    if (!mounted || _isCovered == value) {
      return;
    }
    setState(() => _isCovered = value);
  }

  void _selectDestination(int index) {
    _lastExitPromptAt = null;
    if (index == _selectedIndex) {
      return;
    }
    final outlet = _outletKey.currentState;
    if (outlet == null) return;
    outlet.navigate('/tab${menu.getPath(index)}/');
    setState(() => _selectedIndex = index);
  }

  void _handleSystemBack(BuildContext context) {
    if (_outletKey.currentState?.maybePop() ?? false) {
      _lastExitPromptAt = null;
      return;
    }

    if (_selectedIndex != 0) {
      _selectDestination(0);
      return;
    }

    final now = DateTime.now();
    final lastPromptAt = _lastExitPromptAt;
    if (lastPromptAt == null ||
        now.difference(lastPromptAt) > const Duration(seconds: 2)) {
      _lastExitPromptAt = now;
      KazumiDialog.showToast(message: '再按一次退出应用', context: context);
      return;
    }

    _lastExitPromptAt = null;
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    return RouteVisibility(
      isCovered: _isCovered,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) {
            _handleSystemBack(context);
          }
        },
        child: OrientationBuilder(
          builder: (context, orientation) {
            return orientation == Orientation.portrait
                ? _bottomMenu(context, _selectedIndex)
                : _sideMenu(context, _selectedIndex);
          },
        ),
      ),
    );
  }

  static const _items = [
    (icon: Icons.home_outlined, active: Icons.home_rounded, label: '推荐'),
    (icon: Icons.calendar_month_outlined, active: Icons.calendar_month_rounded, label: '时间表'),
    (icon: Icons.favorite_border_rounded, active: Icons.favorite_rounded, label: '追番'),
    (icon: Icons.person_outline_rounded, active: Icons.person_rounded, label: '我的'),
  ];

  Widget _outlet(BuildContext context) => NotificationListener<NavigationNotification>(
    onNotification: (notification) => !notification.canHandlePop,
    child: RouterOutlet(key: _outletKey),
  );

  Widget _bottomMenu(BuildContext context, int selectedIndex) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: _outlet(context),
      bottomNavigationBar: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(
            color: colors.outlineVariant.withValues(alpha: .45), width: .6))),
        child: NavigationBar(
          destinations: [
            for (final item in _items)
              NavigationDestination(
                selectedIcon: Icon(item.active),
                icon: Icon(item.icon),
                label: item.label,
              ),
          ],
          selectedIndex: selectedIndex,
          onDestinationSelected: _selectDestination,
        ),
      ),
    );
  }

  Widget _sideMenu(BuildContext context, int selectedIndex) {
    final colors = Theme.of(context).colorScheme;
    final height = MediaQuery.sizeOf(context).height - MediaQuery.paddingOf(context).vertical;
    final compact = height < 395;
    return Scaffold(
      body: Row(
        children: [
          EmbeddedNativeControlArea(
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border(right: BorderSide(
                  width: .6, color: colors.outlineVariant.withValues(alpha: .45))),
              ),
              child: NavigationRail(
                backgroundColor: colors.surface,
                minWidth: compact ? 60 : 76,
                scrollable: true,
                groupAlignment: -.26,
                indicatorColor: colors.primaryContainer,
                selectedIconTheme: IconThemeData(color: colors.primary, size: 25),
                unselectedIconTheme: IconThemeData(color: colors.onSurfaceVariant, size: 24),
                selectedLabelTextStyle: TextStyle(color: colors.primary,
                    fontSize: 12, fontWeight: FontWeight.w700),
                unselectedLabelTextStyle: TextStyle(color: colors.onSurfaceVariant,
                    fontSize: 12, fontWeight: FontWeight.w500),
                leading: selectedIndex == 0 ? null : IconButton(
                  tooltip: '搜索',
                  onPressed: () => context.pushNamed('/search/'),
                  icon: const Icon(Icons.search_rounded),
                ),
                labelType: compact ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                destinations: [
                  for (final item in _items)
                    NavigationRailDestination(
                      selectedIcon: Icon(item.active),
                      icon: Icon(item.icon),
                      label: Text(item.label),
                    ),
                ],
                selectedIndex: selectedIndex,
                onDestinationSelected: _selectDestination,
              ),
            ),
          ),
          Expanded(child: _outlet(context)),
        ],
      ),
    );
  }
}
