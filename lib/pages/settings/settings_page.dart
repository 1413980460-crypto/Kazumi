import 'package:flutter/material.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:kazumi/bean/appbar/sys_app_bar.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/bean/widget/content_section.dart';
import 'package:kazumi/bean/widget/tablet_layout.dart';
import 'package:kazumi/pages/settings/player_settings.dart';
import 'package:kazumi/utils/constants.dart';

class _SettingsCategory {
  const _SettingsCategory({
    required this.label,
    required this.description,
    required this.icon,
    required this.path,
  });

  final String label;
  final String description;
  final IconData icon;
  final String path;
}

class _SettingsGroup {
  const _SettingsGroup({this.title, required this.categories});

  final String? title;
  final List<_SettingsCategory> categories;
}

const List<_SettingsGroup> _settingsGroups = [
  _SettingsGroup(
    categories: [
      _SettingsCategory(
        label: '播放',
        description: '解码、渲染与播放行为',
        icon: Icons.display_settings_rounded,
        path: '/settings/player',
      ),
      _SettingsCategory(
        label: '弹幕',
        description: '来源与显示效果',
        icon: Icons.subtitles_rounded,
        path: '/settings/danmaku',
      ),
      _SettingsCategory(
        label: '操作',
        description: '播放器按键映射',
        icon: Icons.keyboard_rounded,
        path: '/settings/keyboard',
      ),
    ],
  ),
  _SettingsGroup(
    title: '资源',
    categories: [
      _SettingsCategory(
        label: '规则',
        description: '番剧资源规则',
        icon: Icons.extension_rounded,
        path: '/settings/plugin',
      ),
      _SettingsCategory(
        label: '下载',
        description: '并发数与保存位置',
        icon: Icons.downloading_rounded,
        path: '/settings/download-settings',
      ),
    ],
  ),
  _SettingsGroup(
    title: '应用',
    categories: [
      _SettingsCategory(
        label: '外观',
        description: '主题、配色与字体',
        icon: Icons.palette_rounded,
        path: '/settings/theme',
      ),
      _SettingsCategory(
        label: '界面',
        description: '启动页面与展示信息',
        icon: Icons.pages_rounded,
        path: '/settings/interface',
      ),
      _SettingsCategory(
        label: '同步',
        description: '追番状态与多设备同步',
        icon: Icons.cloud_rounded,
        path: '/settings/sync',
      ),
      _SettingsCategory(
        label: '网络',
        description: '访问加速与代理',
        icon: Icons.language_rounded,
        path: '/settings/proxy',
      ),
    ],
  ),
  _SettingsGroup(
    title: '其他',
    categories: [
      _SettingsCategory(
        label: '更新',
        description: '应用与规则更新',
        icon: Icons.update_rounded,
        path: '/settings/update',
      ),
      _SettingsCategory(
        label: '存储与日志',
        description: '图片缓存与错误日志',
        icon: Icons.storage_rounded,
        path: '/settings/storage',
      ),
      _SettingsCategory(
        label: '关于',
        description: '版本与开源信息',
        icon: Icons.info_outline_rounded,
        path: '/settings/about',
      ),
    ],
  ),
];

String _normalizePath(String path) =>
    path.endsWith('/') ? path.substring(0, path.length - 1) : path;

bool _isWithinPath(String location, String path) =>
    location == path || location.startsWith('$path/');

String _categoryPath(String location) {
  if (location == '/settings') {
    return '/settings/player';
  }
  for (final group in _settingsGroups) {
    for (final category in group.categories) {
      if (_isWithinPath(location, category.path)) {
        return category.path;
      }
    }
  }
  return location;
}

const _searchTerms = <String,String>{
  '播放':'播放来源测速 首帧 线路 Wi-Fi 移动数据 视频 解码 渲染 倍速 跳过片头 片尾 自动连播 下一集 预加载 预解析 隐私 无痕 画中画',
  '弹幕':'字号 描边 透明度 不透明度 字重 字体 速度 弹幕屏蔽 同步',
  '操作':'快捷键 手势 键盘 按键',
  '规则':'播放源 插件 仓库 站点',
  '下载':'缓存目录 离线 并发',
  '外观':'深色模式 主题色 配色 OLED 纯黑 夜间',
  '界面':'评分 启动页 首页 导航栏 动画',
  '同步':'WebDAV 备份 恢复 Bangumi 历史',
  '网络':'代理 镜像 直连 DNS 加速',
  '更新':'自动更新 版本',
  '存储与日志':'清理 缓存 空间 错误日志 崩溃',
  '关于':'版本号 许可证 开源',
};

class SettingsSearchButton extends StatelessWidget {
  const SettingsSearchButton({super.key, required this.onSelect});
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: '搜索设置',
    icon:const Icon(Icons.search_rounded, size:21),
    onPressed:() async {
      final path = await showDialog<String>(context:context,builder:(_)=>const _FindSetting());
      if (context.mounted && path!=null) onSelect(path);
    },
  );
}

class _FindSetting extends StatefulWidget {
  const _FindSetting();
  @override
  State<_FindSetting> createState()=>_FindSettingState();
}

class _FindSettingState extends State<_FindSetting> {
  String _query='';
  String _clean(String s)=>s.toLowerCase().replaceAll('-', '');
  @override
  Widget build(BuildContext context) {
    final terms=_clean(_query.trim()).split(RegExp(r'\s+'));
    final categories=_settingsGroups.expand((group)=>group.categories).where((c) {
      final text=_clean('${c.label} ${c.description} ${_searchTerms[c.label] ?? ''}');
      return terms.every(text.contains);
    }).toList();
    void open(_SettingsCategory item)=>Navigator.of(context).pop(item.path);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal:18,vertical:22),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480,maxHeight:500),
        child:Column(mainAxisSize:MainAxisSize.min, children:[
          TextField(
            autofocus:true,
            decoration:InputDecoration(
              hintText:'搜索设置，例如「测速」',
              prefixIcon:const Icon(Icons.search_rounded),
              suffixIcon:IconButton(tooltip:'关闭', icon:const Icon(Icons.close_rounded),
                onPressed:()=>Navigator.of(context).pop()),
              border:InputBorder.none,
            ),
            onChanged:(value)=>setState(()=>_query=value),
            onSubmitted:(_){if(categories.length==1) open(categories.single);},
          ),
          const Divider(height:1),
          Flexible(child:categories.isEmpty ?
            const SingleChildScrollView(child:Padding(padding:EdgeInsets.all(22),child:Text('没有匹配的设置分类'))) :
            ListView.builder(shrinkWrap:true, itemCount:categories.length,
              itemBuilder:(context,index) {
                final c=categories[index];
                final words=(_searchTerms[c.label]??'').split(' ').where((s)=>
                  _query.trim().isNotEmpty && terms.any(_clean(s).contains)).toList();
                return ListTile(
                  leading:Icon(c.icon,size:20),
                  title:Text(c.label),
                  subtitle:Text(words.isEmpty ? c.description : words.join(' · ')),
                  trailing:const Icon(Icons.chevron_right_rounded),
                  onTap:()=>open(c),
                );
              })),
        ])));
  }
}

class _SettingsCategorySelected extends Notification {
  const _SettingsCategorySelected(this.path);

  final String path;
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.location});

  final String location;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _outletKey = GlobalKey<RouterOutletState>();
  Object? _categoryNavigation;
  late String _location = _normalizePath(widget.location);

  String get _selectedCategoryPath => _categoryPath(_location);
  bool get _isSecondaryRoute =>
      _location != '/settings' && _location != _selectedCategoryPath;

  @override
  void didUpdateWidget(covariant SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.location != widget.location) {
      _categoryNavigation = null;
      _location = _normalizePath(widget.location);
    }
  }

  void _replaceCategory(String path) {
    final outlet = _outletKey.currentState!;
    // Nested pushes leave _location unchanged, so check the stack as well.
    if (!outlet.canPop &&
        !_isSecondaryRoute &&
        _selectedCategoryPath == path) {
      return;
    }
    _categoryNavigation = null;
    outlet.navigate(path);
    setState(() => _location = path);
  }

  Future<void> _pushCategory(String path) async {
    if (_categoryNavigation != null) return;
    final navigation = Object();
    final previousLocation = _location;
    _categoryNavigation = navigation;
    setState(() => _location = path);
    await _outletKey.currentState!.push<void>(path);
    // Ignore completions from history replaced by a rail selection.
    if (!mounted || _categoryNavigation != navigation) return;
    setState(() {
      _categoryNavigation = null;
      _location = previousLocation;
    });
  }

  /// Honors PopScope, unlike [RouterOutletState.maybePop].
  NavigatorState? get _outletNavigator {
    NavigatorState? navigator;
    void visit(Element element) {
      if (element case StatefulElement(state: final NavigatorState state)) {
        navigator = state;
      } else {
        element.visitChildElements(visit);
      }
    }

    _outletKey.currentContext?.visitChildElements(visit);
    return navigator;
  }

  Future<void> _goBack() async {
    if (await _outletNavigator?.maybePop() ?? false) return;
    if (mounted) _exitSettings();
  }

  void _exitSettings() {
    if (!context.maybePop()) context.navigate('/tab/my');
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth > LayoutBreakpoint.compact['width']!;
      final tablet = wide && useTabletLayout(context);
      final railWidth = tablet ? (constraints.maxWidth * .235).clamp(166.0, 216.0) : 280.0;
      return NavigatorPopHandler<Object?>(
        onPopWithResult: (_) => _goBack(),
        child: Scaffold(
          appBar: wide
              ? SysAppBar(
                  toolbarHeight: tablet ? 52 : null,
                  titleSpacing: tablet ? 0 : null,
                  title: tablet ? const TabletTitle('设置') : const Text('设置'),
                  actions:[SettingsSearchButton(onSelect:_replaceCategory)],
                  leading: BackButton(
                    onPressed: _exitSettings,
                    style: tablet ? IconButton.styleFrom(iconSize: 20) : null,
                  ),
                )
              : null,
          body: SafeArea(
            top: false,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Keep the outlet at the same tree position on resize.
                SizedBox(
                    width: wide ? railWidth : 0,
                  child: Offstage(
                    offstage: !wide,
                      child: DecoratedBox(
                        decoration: BoxDecoration(border: tablet ? BorderDirectional(
                          end: BorderSide(color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .40)),
                        ) : null),
                        child: _SettingsRail(
                          selectedPath: _selectedCategoryPath,
                          onSelect: _replaceCategory,
                        ),
                      ),
                  ),
                ),
                Expanded(
                  child: SettingsPaneScope(
                    embedded: wide,
                    showBackButton: _isSecondaryRoute,
                    onBack: _goBack,
                    child: NotificationListener<_SettingsCategorySelected>(
                      onNotification: (notification) {
                        _pushCategory(notification.path);
                        return true;
                      },
                      child: Theme(
                        data: Theme.of(context).copyWith(
                          pageTransitionsTheme: settingsPageTransitionsTheme,
                        ),
                        child: RouterOutlet(key: _outletKey),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class SettingsIndexPage extends StatelessWidget {
  const SettingsIndexPage({super.key});

  @override
  Widget build(BuildContext context) {
    if (SettingsPaneScope.of(context)?.embedded ?? false) {
      return const PlayerSettingsPage();
    }
    return SettingsListPage(
      title: '设置',
      actions:[SettingsSearchButton(
        onSelect:(path)=>_SettingsCategorySelected(path).dispatch(context),
      )],
      sections: [
        for (final group in _settingsGroups)
          SettingsSection(
            title: group.title == null ? null : Text(group.title!),
            tiles: [
              for (final category in group.categories)
                SettingsCategoryTile(
                  icon: category.icon,
                  title: category.label,
                  description: category.description,
                  onTap: () =>
                      _SettingsCategorySelected(category.path).dispatch(context),
                ),
            ],
          ),
      ],
    );
  }
}

class _SettingsRail extends StatelessWidget {
  const _SettingsRail({required this.selectedPath, required this.onSelect});

  final String selectedPath;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final tablet = useTabletLayout(context);
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(4, 0, 0, 12),
        children: [
          for (final group in _settingsGroups) ...[
            if (group.title != null)
              Padding(
                padding: tablet ? const EdgeInsets.fromLTRB(20, 12, 12, 4)
                    : const EdgeInsets.fromLTRB(28, 16, 28, 8),
                child: tablet ? Semantics(header: true, child: Text(group.title!,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ))) : SectionHeader(title: Text(group.title!)),
              ),
            for (final category in group.categories)
              _RailDestination(
                category: category,
                selected: selectedPath == category.path,
                onTap: () => onSelect(category.path),
              ),
          ],
        ],
      ),
    );
  }
}

class _RailDestination extends StatelessWidget {
  const _RailDestination({
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final _SettingsCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (useTabletLayout(context)) {
      final foreground = selected ? colorScheme.primary : colorScheme.onSurfaceVariant;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Semantics(
          selected: selected, button: true,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Ink(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: BoxDecoration(
                      color: selected ? colorScheme.primary.withValues(alpha: .12) : null,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Row(children: [
                      Icon(category.icon, size: 18, color: foreground),
                      const SizedBox(width: 11),
                      Expanded(child: Text(category.label,
                        style: textTheme.labelLarge?.copyWith(
                          color: foreground, fontSize: 14,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        ))),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final foreground = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: selected ? colorScheme.secondaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 56,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Icon(category.icon, size: 24, color: foreground),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    category.label,
                    style: textTheme.labelLarge?.copyWith(color: foreground),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
