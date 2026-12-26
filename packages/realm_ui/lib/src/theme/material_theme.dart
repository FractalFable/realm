import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';

import 'leaf.dart';
import 'realm_colors.dart';
import 'realm_texts.dart';
import 'realm_theme.dart';

/// Dresses Material's widgets in the [RealmStyle] of the operator's
/// [AppBranding] (including Tavern's [VenueBranding] subtype), for the screens
/// that still use them.
ThemeData buildRealmTheme(
  AppBranding branding, {
  Brightness brightness = .light,
}) => materialThemeOf(RealmStyle(branding, brightness: brightness));

/// Like [buildRealmTheme], for a [style] that is there already.
ThemeData materialThemeOf(RealmStyle style) {
  final RealmStyle(:colors, :texts, :brightness) = style;
  final scheme = _scheme(colors, brightness);
  final control = Leaf.border(Leaf.control);
  final button = ButtonStyle(
    shape: WidgetStatePropertyAll(control),
    textStyle: WidgetStatePropertyAll(texts.label),
    minimumSize: const WidgetStatePropertyAll(Size(64, 44)),
  );
  OutlineInputBorder field(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: Leaf.control,
        borderSide: BorderSide(color: color, width: width),
      );
  return ThemeData(
    colorScheme: scheme,
    extensions: [style],
    fontFamily: RealmTexts.sans,
    textTheme: _textTheme(texts),
    scaffoldBackgroundColor: colors.ground,
    canvasColor: colors.raised,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.ground,
      foregroundColor: colors.ink,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: texts.heading,
      shape: Border(bottom: BorderSide(color: colors.line)),
    ),
    filledButtonTheme: FilledButtonThemeData(style: button),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: button.copyWith(
        side: WidgetStateProperty.resolveWith(
          (states) => switch (states) {
            _ when states.contains(WidgetState.disabled) => BorderSide(
              color: colors.line,
            ),
            // For people who use the keyboard.
            _ when states.contains(WidgetState.focused) => BorderSide(
              color: colors.brand,
              width: 2,
            ),
            _ => BorderSide(color: colors.lineStrong),
          },
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: button),
    segmentedButtonTheme: SegmentedButtonThemeData(style: button),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.brand,
      foregroundColor: colors.onBrand,
      shape: control,
      extendedTextStyle: texts.label,
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: Leaf.border(Leaf.card, side: BorderSide(color: colors.line)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.raised,
      titleTextStyle: texts.heading,
      contentTextStyle: texts.body,
      shape: Leaf.border(Leaf.sheet),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.raised,
      shape: const RoundedRectangleBorder(
        borderRadius: .only(topLeft: .circular(6), topRight: .circular(32)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.raised,
      textStyle: texts.label,
      shape: Leaf.border(Leaf.control, side: BorderSide(color: colors.line)),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(colors.raised),
        shape: WidgetStatePropertyAll(control),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surface,
      selectedColor: colors.brandSoft,
      side: BorderSide(color: colors.lineStrong),
      shape: Leaf.border(Leaf.small),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      border: field(colors.lineStrong),
      enabledBorder: field(colors.lineStrong),
      disabledBorder: field(colors.line),
      focusedBorder: field(colors.brand, 2),
      errorBorder: field(colors.danger),
      focusedErrorBorder: field(colors.danger, 2),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: .floating,
      backgroundColor: colors.night,
      contentTextStyle: texts.body.copyWith(color: colors.onNight),
      shape: control,
    ),
    tooltipTheme: TooltipThemeData(
      textStyle: texts.small.copyWith(color: colors.onNight),
      decoration: BoxDecoration(color: colors.night, borderRadius: Leaf.small),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.brandSoft,
      indicatorShape: Leaf.border(Leaf.small),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: colors.surface,
      indicatorColor: colors.brandSoft,
      indicatorShape: Leaf.border(Leaf.small),
    ),
    dividerTheme: DividerThemeData(color: colors.line),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: colors.brand,
      linearTrackColor: colors.sunken,
    ),
  );
}

ColorScheme _scheme(RealmColors colors, Brightness brightness) => ColorScheme(
  brightness: brightness,
  primary: colors.brand,
  onPrimary: colors.onBrand,
  primaryContainer: colors.brandSoft,
  onPrimaryContainer: colors.onBrandSoft,
  secondary: colors.leaf,
  onSecondary: colors.ground,
  secondaryContainer: colors.leafSoft,
  onSecondaryContainer: colors.onLeafSoft,
  tertiary: colors.ember,
  onTertiary: colors.ground,
  tertiaryContainer: colors.emberSoft,
  onTertiaryContainer: colors.onEmberSoft,
  error: colors.danger,
  onError: colors.onDanger,
  errorContainer: colors.dangerSoft,
  onErrorContainer: colors.onDangerSoft,
  surface: colors.ground,
  onSurface: colors.ink,
  onSurfaceVariant: colors.inkSoft,
  surfaceContainerLowest: colors.raised,
  surfaceContainerLow: colors.surface,
  surfaceContainer: colors.surface,
  surfaceContainerHigh: colors.raised,
  surfaceContainerHighest: colors.sunken,
  outline: colors.lineStrong,
  outlineVariant: colors.line,
  inverseSurface: colors.night,
  onInverseSurface: colors.onNight,
  inversePrimary: colors.brandSoft,
);

TextTheme _textTheme(RealmTexts texts) {
  TextStyle hand(double size) => texts.title.copyWith(fontSize: size);
  return TextTheme(
    displayLarge: hand(56),
    displayMedium: hand(46),
    displaySmall: texts.display,
    headlineLarge: hand(34),
    headlineMedium: texts.title,
    headlineSmall: hand(25),
    titleLarge: texts.heading,
    titleMedium: texts.name,
    titleSmall: texts.name.copyWith(fontSize: 15.5),
    bodyLarge: texts.body.copyWith(fontSize: 17.5),
    bodyMedium: texts.body,
    bodySmall: texts.small.copyWith(color: texts.color),
    labelLarge: texts.label,
    labelMedium: texts.label.copyWith(fontSize: 14),
    labelSmall: texts.tiny.copyWith(color: texts.color),
  );
}
