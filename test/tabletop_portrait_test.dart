import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/pages/video/player_content_tabs.dart';
import 'package:kazumi/pages/video/video_page_layout.dart';

const _ratio = 2.75;
const _inner = Size(1672 / _ratio, 2364 / _ratio);
const _cover = Size(1168 / _ratio, 1712 / _ratio);
const _crease = 1182 / _ratio;
const _surface = ValueKey('surface');
const _controls = ValueKey('controls');
const _episodes = ValueKey('episodes');

ui.DisplayFeature _fold({
  Rect bounds = const Rect.fromLTRB(0, _crease, 608, _crease),
  bool flat = false,
}) => ui.DisplayFeature(
  bounds: bounds,
  type: ui.DisplayFeatureType.fold,
  state: flat
      ? ui.DisplayFeatureState.postureFlat
      : ui.DisplayFeatureState.postureHalfOpened,
);

Widget _app({
  Size size = _inner,
  List<ui.DisplayFeature> features = const [],
  bool? manual,
  bool fullscreen = false,
  bool pip = false,
  double top = 140 / _ratio,
  double bottom = 0,
}) {
  final padding = EdgeInsets.only(top: top, bottom: bottom);
  return MaterialApp(
    theme: ThemeData(platform: TargetPlatform.android),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        devicePixelRatio: _ratio,
        padding: padding,
        viewPadding: padding,
        displayFeatures: features,
      ),
      child: Scaffold(
        body: VideoPageLayout(
          fullscreen: fullscreen,
          isPip: pip,
          playerBuilder: (_, layout) => const SizedBox.expand(key: _surface),
          tabs: const SizedBox.expand(key: _episodes),
          tabletop: manual,
          tabletopControls: const SizedBox.expand(key: _controls),
        ),
      ),
    ),
  );
}

void main() {
  void setScreen(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = _ratio;
    tester.view.physicalSize = size * _ratio;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
  }

  void checkPanes(WidgetTester tester, double top, double bottom) {
    final video = tester.getRect(find.byKey(_surface));
    final controls = tester.getRect(find.byKey(_controls));
    final episodes = tester.getRect(find.byKey(_episodes));
    expect(video.bottom, closeTo(top - 8, .01));
    expect(controls.top, closeTo(bottom + 8, .01));
    expect(episodes.top, closeTo(controls.top, .01));
    expect(episodes.left, closeTo(controls.right, .01));
    expect(video.width, closeTo(episodes.width + controls.width, .01));
    expect(tester.takeException(), isNull);
  }

  testWidgets('18 Fold opens and leaves tabletop at the 1182 px portrait crease', (tester) async {
    setScreen(tester, _inner);
    await tester.pumpWidget(_app(features: [_fold(flat: true)]));
    final player = tester.element(find.byKey(_surface));
    final tabs = tester.element(find.byKey(_episodes));
    expect(find.byKey(_controls), findsNothing);
    await tester.pumpWidget(_app(features: [_fold()]));
    checkPanes(tester, _crease, _crease);
    expect(tester.getRect(find.byKey(_surface)).bottom * _ratio, closeTo(1160, .01));
    expect(tester.getRect(find.byKey(_controls)).top * _ratio, closeTo(1204, .01));
    await tester.pumpWidget(_app(features: [_fold(flat: true)]));
    expect(find.byKey(_controls), findsNothing);
    expect(tester.element(find.byKey(_surface)), same(player));
    expect(tester.element(find.byKey(_episodes)), same(tabs));
  });

  testWidgets('manual split ignores asymmetric insets and tracks the full window', (tester) async {
    setScreen(tester, _inner);
    for (final bars in [(51.0, 0.0), (0.0, 30.0), (44.0, 18.0)]) {
      await tester.pumpWidget(_app(manual: true, top: bars.$1, bottom: bars.$2));
      checkPanes(tester, _crease, _crease);
    }
    final shifted = _fold(bounds: const Rect.fromLTRB(0, 404, 608, 411));
    await tester.pumpWidget(_app(manual: true, features: [shifted]));
    checkPanes(tester, 404, 411);
  });

  testWidgets('manual exit, vertical fold, cover, fullscreen and PiP stay clear', (tester) async {
    setScreen(tester, _inner);
    final vertical = _fold(bounds: const Rect.fromLTRB(304, 0, 304, 860));
    for (final app in [
      _app(manual: false, features: [_fold()]),
      _app(manual: true, features: [vertical]),
      _app(fullscreen: true, features: [_fold()]),
      _app(pip: true, features: [_fold()]),
    ]) {
      await tester.pumpWidget(app);
      expect(find.byKey(_controls), findsNothing);
    }
    tester.view.physicalSize = _cover * _ratio;
    await tester.pumpWidget(_app(size: _cover, manual: true));
    expect(find.byKey(_controls), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('portrait entry sits by the tabs and stays out of the lower pane', (tester) async {
    setScreen(tester, _inner);
    final controller = TabController(length: 2, vsync: tester);
    addTearDown(controller.dispose);
    var entered = false;
    Widget tabs(double width) => MaterialApp(
      home: Scaffold(body: SizedBox(width: width, child: PlayerContentTabs(
        controller: controller,
        onEpisodesSelected: () {},
        onTabletop: () => entered = true,
        onSwitchSource: () {},
      ))),
    );
    await tester.pumpWidget(tabs(608));
    await tester.tap(find.text('悬停'));
    expect(entered, isTrue);
    await tester.pumpWidget(tabs(284));
    expect(find.text('悬停'), findsNothing);
    expect(find.byTooltip('换源看本集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
