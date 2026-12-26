import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme, ThemeExtension;
import 'package:realm_core/realm_core.dart';

import 'realm_colors.dart';
import 'realm_texts.dart';

/// How Realm looks for one operator, in light or in the dark.
///
/// Widgets get it from [RealmStyle.of].
@immutable
class RealmStyle extends ThemeExtension<RealmStyle> {
  /// The look for the operator's [branding].
  factory RealmStyle(AppBranding branding, {Brightness brightness = .light}) =>
      RealmStyle._(
        brand: Color(branding.primaryColorArgb),
        brightness: brightness,
      );

  RealmStyle._({required this.brand, required this.brightness})
    : colors = RealmColors.of(brand, brightness);

  /// The look before anybody knows whose app this is.
  factory RealmStyle.neutral({Brightness brightness = .light}) =>
      RealmStyle._(brand: RealmColors.moss, brightness: brightness);

  /// The operator's color as they picked it.
  final Color brand;

  /// Whether this is for light or dark.
  final Brightness brightness;

  /// All colors.
  final RealmColors colors;

  /// All text styles.
  late final texts = RealmTexts(color: colors.ink, soft: colors.inkSoft);

  /// The look around [context].
  static RealmStyle of(BuildContext context) {
    final own = context.dependOnInheritedWidgetOfExactType<RealmTheme>();
    if (own != null) {
      return own.style;
    }
    // Screens that still use Material bring the look in its theme.
    final theme = Theme.of(context);
    return theme.extension<RealmStyle>() ??
        RealmStyle._(
          brand: theme.colorScheme.primary,
          brightness: theme.brightness,
        );
  }

  @override
  RealmStyle copyWith() => this;

  @override
  RealmStyle lerp(RealmStyle? other, double t) =>
      other == null || t < 0.5 ? this : other;

  @override
  bool operator ==(Object other) =>
      other is RealmStyle &&
      other.brand == brand &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(brand, brightness);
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

  /// The text styles around this widget.
  RealmTexts get texts => RealmStyle.of(this).texts;
}
