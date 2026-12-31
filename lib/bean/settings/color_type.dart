import 'package:flutter/material.dart';

const String systemSchemeLabel = '跟随系统';

const Color defaultThemeSeed = Color(0xFFFF906E);

/// A neutral canvas for artwork. Other seeds still use the full Material palette.
ColorScheme kazumiScheme(Color seed, Brightness brightness) {
  final base = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  if (seed.toARGB32() != defaultThemeSeed.toARGB32()) return base;
  final dark = brightness == Brightness.dark;
  final ink = dark ? const Color(0xfff6f5f7) : const Color(0xff191a21);
  final canvas = dark ? const Color(0xff101116) : const Color(0xfffaf9f7);
  final accent = dark ? defaultThemeSeed : const Color(0xffac3d22);
  final onAccent = dark ? const Color(0xff30120b) : Colors.white;
  final tint = dark ? const Color(0xff442a27) : const Color(0xffffe4d9);
  final onTint = dark ? const Color(0xffffbb9f) : const Color(0xff842f19);
  return base.copyWith(
    primary: accent, onPrimary: onAccent,
    primaryContainer: tint, onPrimaryContainer: onTint,
    secondary: accent, onSecondary: onAccent,
    secondaryContainer: tint, onSecondaryContainer: onTint,
    surface: canvas, onSurface: ink,
    surfaceTint: Colors.transparent,
    surfaceDim: dark ? const Color(0xff0b0c10) : const Color(0xffdfdedd),
    surfaceBright: dark ? const Color(0xff383941) : Colors.white,
    surfaceContainerLowest: dark ? const Color(0xff0a0b10) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xff18191f) : const Color(0xfff5f4f2),
    surfaceContainer: dark ? const Color(0xff1e2028) : const Color(0xffefeeec),
    surfaceContainerHigh: dark ? const Color(0xff262832) : const Color(0xffeae9e7),
    surfaceContainerHighest: dark ? const Color(0xff30323c) : const Color(0xffe2e2e3),
    onSurfaceVariant: dark ? const Color(0xffb5b6c2) : const Color(0xff575860),
    outline: dark ? const Color(0xff898b99) : const Color(0xff777983),
    outlineVariant: dark ? const Color(0xff3b3c47) : const Color(0xffd8d8dc),
    inverseSurface: ink, onInverseSurface: canvas,
  );
}

const List<({String label, Color color})> themeSeeds = [
  (label: '暮珊瑚', color: defaultThemeSeed),
  (label: '绿色', color: Colors.green),
  (label: '青色', color: Colors.teal),
  (label: '蓝色', color: Colors.blue),
  (label: '靛蓝色', color: Colors.indigo),
  (label: '紫罗兰色', color: Color(0xff6750a4)),
  (label: '粉红色', color: Colors.pink),
  (label: '黄色', color: Colors.yellow),
  (label: '橙色', color: Colors.orange),
  (label: '深橙色', color: Colors.deepOrange),
];
