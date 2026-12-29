import 'package:flutter/widgets.dart';
import 'package:realm_core/realm_core.dart';

import 'leaf.dart';
import 'plates.dart';
import 'realm_colors.dart';
import 'realm_texts.dart';

/// How Realm looks for one operator, in light or in the dark.
///
/// Widgets get it from [RealmStyle.of].
@immutable
class RealmStyle {
  /// The look for the operator's [branding].
  factory RealmStyle(
    AppBranding branding, {
    Brightness brightness = .light,
    RealmFinish finish = .leaf,
  }) => RealmStyle._(
    brand: Color(branding.primaryColorArgb),
    brightness: brightness,
    finish: finish,
  );

  RealmStyle._({
    required this.brand,
    required this.brightness,
    required this.finish,
  }) : colors = RealmColors.of(brand, brightness, finish: finish);

  /// The look before anybody knows whose app this is.
  factory RealmStyle.neutral({
    Brightness brightness = .light,
    RealmFinish finish = .leaf,
  }) => RealmStyle._(
    brand: RealmColors.moss,
    brightness: brightness,
    finish: finish,
  );

  /// The operator's color as they picked it.
  final Color brand;

  /// Whether this is for light or dark.
  final Brightness brightness;

  /// What everything is made of.
  final RealmFinish finish;

  /// Whether this is a page of a manga.
  bool get isInk => finish == .ink;

  /// All colors.
  final RealmColors colors;

  /// All text styles.
  late final texts = RealmTexts(
    color: colors.ink,
    soft: colors.inkSoft,
    isInk: isInk,
  );

  /// The outline of a [part], for what is clipped.
  ShapeBorder shapeOf(RealmPart part) =>
      isInk ? InkShape(part.cut) : Leaf.border(part.leaf);

  /// How a [part] looks. Only a page of ink has paper [under] it, that sticks
  /// out by [reach], and [dots] on it.
  Decoration plate(
    RealmPart part, {
    Color? color,
    Gradient? gradient,
    Color? line,
    double width = 1,
    Color? under,
    double reach = 3,
    Color? dots,
    InkCut? cut,
  }) => isInk
      ? InkDecoration(
          cut: cut ?? part.cut,
          color: color,
          gradient: gradient,
          line: line,
          width: width,
          under: under,
          reach: reach,
          dots: dots,
        )
      : BoxDecoration(
          color: color,
          gradient: gradient,
          borderRadius: part.leaf,
          border: line == null ? null : Border.all(color: line, width: width),
        );

  /// The look around [context]. It is nobody's own where there is no
  /// [RealmTheme], such as in a preview.
  static RealmStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<RealmTheme>()?.style ??
      RealmStyle.neutral(
        brightness: MediaQuery.maybePlatformBrightnessOf(context) ?? .light,
      );

  @override
  bool operator ==(Object other) =>
      other is RealmStyle &&
      other.brand == brand &&
      other.brightness == brightness &&
      other.finish == finish;

  @override
  int get hashCode => Object.hash(brand, brightness, finish);
}

/// Gives the widgets in [child] their look.
class RealmTheme extends InheritedTheme {
  /// Creates a theme.
  const RealmTheme({required this.style, required super.child, super.key});

  /// The look.
  final RealmStyle style;

  @override
  bool updateShouldNotify(RealmTheme old) => old.style != style;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      RealmTheme(style: style, child: child);
}

/// Short ways to the look around a widget.
extension RealmLook on BuildContext {
  /// The colors around this widget.
  RealmColors get colors => RealmStyle.of(this).colors;

  /// Whether this widget is on a page of ink.
  bool get isInk => RealmStyle.of(this).isInk;

  /// The text styles around this widget.
  RealmTexts get texts => RealmStyle.of(this).texts;
}
