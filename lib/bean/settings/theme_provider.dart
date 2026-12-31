import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:kazumi/bean/settings/color_type.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/utils/theme.dart';

class ThemeProvider extends ChangeNotifier {
  ThemeProvider() {
    _derive();
    _loadSystemSchemes();
  }

  late ThemeMode themeMode;
  late Color seedColor;
  late ThemeData light;
  late ThemeData dark;

  /// Always false when the system offers no palette.
  late bool useDynamicColor;

  ({ColorScheme light, ColorScheme dark})? _systemSchemes;

  ColorScheme? systemScheme(Brightness brightness) =>
      brightness == Brightness.light
          ? _systemSchemes?.light
          : _systemSchemes?.dark;

  /// Returns true if the effective theme is dark mode.
  /// Automatically gets platform brightness when themeMode is ThemeMode.system.
  bool isEffectiveDark() {
    if (themeMode == ThemeMode.dark) return true;
    if (themeMode == ThemeMode.light) return false;
    final platformBrightness =
        SchedulerBinding.instance.platformDispatcher.platformBrightness;
    return platformBrightness == Brightness.dark;
  }

  /// Call after writing an appearance setting.
  void refresh() {
    _derive();
    notifyListeners();
  }

  void _derive() {
    themeMode = switch (GStorage.getSetting(SettingsKeys.themeMode)) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
    final storedColor = GStorage.getSetting(SettingsKeys.themeColor);
    seedColor = storedColor == 'default'
        ? defaultThemeSeed
        : Color(int.parse(storedColor, radix: 16));
    useDynamicColor = _systemSchemes != null &&
        GStorage.getSetting(SettingsKeys.useDynamicColor);

    light = _themeOf(Brightness.light);
    final darkTheme = _themeOf(Brightness.dark);
    dark = GStorage.getSetting(SettingsKeys.oledEnhance)
        ? oledDarkTheme(darkTheme)
        : darkTheme;
  }

  ThemeData _themeOf(Brightness brightness) {
    final colors = (useDynamicColor ? systemScheme(brightness) : null) ??
        kazumiScheme(seedColor, brightness);
    final theme = ThemeData(
      useMaterial3: true,
      fontFamily: GStorage.getSetting(SettingsKeys.useSystemFont)
          ? null
          : customAppFontFamily,
      brightness: brightness,
      colorScheme: colors,
      progressIndicatorTheme: progressIndicatorTheme2024,
      sliderTheme: sliderTheme2024,
      pageTransitionsTheme: pageTransitionsTheme2024,
    );
    final text = theme.textTheme;
    return theme.copyWith(
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 2,
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        shape: const StadiumBorder(),
      ),
      appBarTheme: AppBarThemeData(
        backgroundColor: colors.surface,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: text.titleLarge?.copyWith(
          color: colors.onSurface, fontWeight: FontWeight.w700),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        elevation: 0,
        height: 68,
        indicatorColor: colors.primaryContainer,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
          color: states.contains(WidgetState.selected) ? colors.primary : colors.onSurfaceVariant,
          size: 24,
        )),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => text.labelMedium!.copyWith(
          color: states.contains(WidgetState.selected) ? colors.primary : colors.onSurfaceVariant,
          fontWeight: states.contains(WidgetState.selected) ? FontWeight.bold : FontWeight.w500,
        )),
      ),
    );
  }

  Future<void> _loadSystemSchemes() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette != null) {
        _systemSchemes = (
          light: palette.toColorScheme(),
          dark: palette.toColorScheme(brightness: Brightness.dark),
        );
      } else {
        final accent = await DynamicColorPlugin.getAccentColor();
        if (accent == null) return;
        _systemSchemes = (
          light: ColorScheme.fromSeed(seedColor: accent),
          dark: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
          ),
        );
      }
      refresh();
    } on PlatformException catch (e) {
      KazumiLogger().w('Theme: load system palette failed', error: e);
    }
  }
}
