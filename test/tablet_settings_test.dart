import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/bean/settings/settings_detail_scaffold.dart';
import 'package:kazumi/bean/settings/settings_list.dart';
import 'package:kazumi/utils/constants.dart' show sliderTheme2024;

void main() {
  const inner = Size(2364, 1672);
  const cover = Size(1168, 1712);

  Future<void> settings(WidgetTester tester, {
    Size window = inner,
    bool embedded = true,
    double scale = 1,
    ValueChanged<double>? onChange,
    ValueChanged<bool?>? onToggle,
    VoidCallback? onReset,
  }) async {
    tester.view.devicePixelRatio = 2.75;
    tester.view.physicalSize = window;
    final panel = SettingsSection(tiles: [
      SettingsTile.switchTile(
        title: const Text('描边'), initialValue: true,
        onToggle: onToggle ?? (_) {},
      ),
      SettingsSliderTile(
        title: const Text('控制栏停留时间'),
        min: 0, max: 10, value: 5, divisions: 20, valueLabel: '5 秒',
        onChanged: onChange ?? (_) {},
      ),
      SettingsSliderTile(
        title: const Text('不透明度'),
        min: 0, max: 1, value: .75, valueLabel: '75%', onChanged: (_) {},
      ),
      SettingsTile(
        title: const Text('播放来源测速'),
        description: const Text('Wi-Fi · 自动 8 路　移动数据 · 手动'),
        trailing: const Icon(Icons.tune_rounded), onPressed: (_) {},
      ),
    ]);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(
        platform: TargetPlatform.android, useMaterial3: true,
        sliderTheme: sliderTheme2024,
      ),
      home: Builder(builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: Padding(
          padding: EdgeInsets.only(left: !embedded ? 0 : window.width > window.height ? 202 : 166),
          child: SettingsPaneScope(
            embedded: embedded, showBackButton: false, onBack: () {},
            child: embedded
              ? SettingsListPage(title: '弹幕', sections: [panel], onReset: onReset)
              : SingleChildScrollView(child: panel),
          ),
        )),
      )),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  testWidgets('inline slider aligns and responds to a drag in the inner pane', (tester) async {
    addTearDown(tester.view.reset);
    double? next;
    await settings(tester, onChange: (v) => next = v);
    final slider = find.byType(Slider).first;
    expect(tester.getCenter(slider).dy,
      closeTo(tester.getCenter(find.text('控制栏停留时间')).dy, 1));
    expect(tester.getCenter(slider).dy, closeTo(tester.getCenter(find.text('5 秒')).dy, 1));
    expect(tester.getSize(slider).height, greaterThanOrEqualTo(48));
    await tester.drag(slider, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(next, greaterThan(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('switch row preserves gesture semantics and reset stays separate', (tester) async {
    addTearDown(tester.view.reset);
    final values = <bool?>[];
    var resets = 0;
    await settings(tester, onToggle: values.add, onReset: () => resets++);
    expect(tester.getSize(find.byType(SettingsTileFrame).first).height, greaterThanOrEqualTo(48));
    await tester.tap(find.text('描边'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(values, [null, false]);
    expect(resets, 0);
    await tester.tap(find.byTooltip('恢复默认'));
    expect(resets, 1);
  });

  testWidgets('narrow inner pane and larger fonts can stack the slider', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in [inner.flipped, inner]) {
      await settings(tester, window: size, scale: 1.65);
      expect(tester.getCenter(find.byType(Slider).first).dy,
        greaterThan(tester.getCenter(find.text('控制栏停留时间')).dy));
    }
  });

  testWidgets('phone and standalone player sheets retain the original layout', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in [cover, cover.flipped, inner]) {
      await settings(tester, window: size, embedded: false);
      expect(tester.getCenter(find.byType(Slider).first).dy,
        greaterThan(tester.getCenter(find.text('控制栏停留时间')).dy));
    }
  });
}
