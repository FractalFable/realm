import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The colors of a quiet forest: morning mist when it is light, moonlight when
/// it is dark. Only [brand] and what goes with it come from the operator.
///
/// Every `on` color can be read on the one that it is named after. [ink],
/// [inkSoft], [brand], [leaf], [ember], [danger], and [rare] can be read on [ground],
/// [surface], [raised], and [sunken]. [brand] can also be read on [leafSoft],
/// [emberSoft], and [dangerSoft].
@immutable
class RealmColors {
  const RealmColors._({
    required this.ground,
    required this.surface,
    required this.raised,
    required this.sunken,
    required this.ink,
    required this.inkSoft,
    required this.line,
    required this.lineStrong,
    required this.brand,
    required this.onBrand,
    required this.brandSoft,
    required this.onBrandSoft,
    required this.leaf,
    required this.leafSoft,
    required this.onLeafSoft,
    required this.ember,
    required this.emberSoft,
    required this.onEmberSoft,
    required this.danger,
    required this.onDanger,
    required this.dangerSoft,
    required this.onDangerSoft,
    required this.rare,
    required this.night,
    required this.onNight,
  });

  /// The colors for an operator whose own color is [brand]. It stays as it is
  /// where it can be read, and gets darker or lighter where it cannot.
  factory RealmColors.of(Color brand, Brightness brightness) {
    final base = brightness == .light ? _light : _dark;
    final own = brand.withValues(alpha: 1);
    final grounds = [
      ...[base.ground, base.surface, base.raised, base.sunken],
      ...[base.leafSoft, base.emberSoft, base.dangerSoft],
    ];
    final readable = _readable(own, on: grounds, towards: base.ink);
    final soft = Color.lerp(
      base.surface,
      own,
      brightness == .light ? 0.16 : 0.3,
    )!;
    return RealmColors._(
      ground: base.ground,
      surface: base.surface,
      raised: base.raised,
      sunken: base.sunken,
      ink: base.ink,
      inkSoft: base.inkSoft,
      line: base.line,
      lineStrong: base.lineStrong,
      brand: readable,
      onBrand: _bestOf(readable, base.raised, base.ground, base.ink),
      brandSoft: soft,
      onBrandSoft: _readable(own, on: [soft], towards: base.ink, ratio: 7),
      leaf: base.leaf,
      leafSoft: base.leafSoft,
      onLeafSoft: base.onLeafSoft,
      ember: base.ember,
      emberSoft: base.emberSoft,
      onEmberSoft: base.onEmberSoft,
      danger: base.danger,
      onDanger: base.onDanger,
      dangerSoft: base.dangerSoft,
      onDangerSoft: base.onDangerSoft,
      rare: base.rare,
      night: base.night,
      onNight: base.onNight,
    );
  }

  /// The forest's own green, for screens that are nobody's brand yet.
  static const moss = Color(0xFF2E6B4A);

  static const _light = RealmColors._(
    ground: Color(0xFFE8EFE9),
    surface: Color(0xFFF7FAF6),
    raised: Color(0xFFFFFFFF),
    sunken: Color(0xFFDCE6DE),
    ink: Color(0xFF14251E),
    inkSoft: Color(0xFF44564C),
    line: Color(0xFFC2D0C6),
    lineStrong: Color(0xFF6A7D72),
    brand: moss,
    onBrand: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFCFE4D5),
    onBrandSoft: Color(0xFF12402A),
    leaf: Color(0xFF2A6545),
    leafSoft: Color(0xFFCBE3D1),
    onLeafSoft: Color(0xFF12402A),
    ember: Color(0xFF7A4E08),
    emberSoft: Color(0xFFF5E2B8),
    onEmberSoft: Color(0xFF4E3203),
    danger: Color(0xFF9E2F27),
    onDanger: Color(0xFFFFFFFF),
    dangerSoft: Color(0xFFF6D8D2),
    onDangerSoft: Color(0xFF6B1711),
    rare: Color(0xFFA81C80),
    night: Color(0xFF1B2F27),
    onNight: Color(0xFFE6F0E9),
  );

  static const _dark = RealmColors._(
    ground: Color(0xFF0D1816),
    surface: Color(0xFF152320),
    raised: Color(0xFF1C2D29),
    sunken: Color(0xFF243732),
    ink: Color(0xFFDFEAE3),
    inkSoft: Color(0xFFABBDB3),
    line: Color(0xFF30453F),
    lineStrong: Color(0xFF7F958B),
    brand: moss,
    onBrand: Color(0xFF0D1816),
    brandSoft: Color(0xFF234A36),
    onBrandSoft: Color(0xFFC4EBCF),
    leaf: Color(0xFF8FCDA3),
    leafSoft: Color(0xFF1F4331),
    onLeafSoft: Color(0xFFC4EBCF),
    ember: Color(0xFFE5BC6A),
    emberSoft: Color(0xFF40300E),
    onEmberSoft: Color(0xFFF7DFA9),
    danger: Color(0xFFF2A79E),
    onDanger: Color(0xFF3D0B07),
    dangerSoft: Color(0xFF521E19),
    onDangerSoft: Color(0xFFFAD3CD),
    rare: Color(0xFFFF8AD8),
    night: Color(0xFFDFEAE3),
    onNight: Color(0xFF14251E),
  );

  /// Behind everything.
  final Color ground;

  /// Cards, bars, and fields, which lie on the [ground].
  final Color surface;

  /// Dialogs, menus, and sheets, which float above the rest.
  final Color raised;

  /// What is set into a surface, such as tracks and quiet labels.
  final Color sunken;

  /// Text and icons.
  final Color ink;

  /// Text and icons that are less important.
  final Color inkSoft;

  /// Thin lines that only divide.
  final Color line;

  /// Outlines that show where a control is.
  final Color lineStrong;

  /// The operator's color: the main action, links, and what is chosen.
  final Color brand;

  /// On [brand].
  final Color onBrand;

  /// A breath of the operator's color, behind what is chosen.
  final Color brandSoft;

  /// On [brandSoft].
  final Color onBrandSoft;

  /// All is well, or done.
  final Color leaf;

  /// Behind what is well.
  final Color leafSoft;

  /// On [leafSoft].
  final Color onLeafSoft;

  /// Somebody should look at this.
  final Color ember;

  /// Behind what somebody should look at.
  final Color emberSoft;

  /// On [emberSoft].
  final Color onEmberSoft;

  /// Something is wrong, or gets lost.
  final Color danger;

  /// On [danger].
  final Color onDanger;

  /// Behind what is wrong.
  final Color dangerSoft;

  /// On [dangerSoft].
  final Color onDangerSoft;

  /// Around something special, such as a card that nobody else has.
  final Color rare;

  /// The opposite of the ground, for short messages and tooltips.
  final Color night;

  /// On [night].
  final Color onNight;

  /// How well [a] can be read on [b], from 1 to 21. Text needs 4.5.
  static double contrast(Color a, Color b) {
    final (x, y) = (a.computeLuminance(), b.computeLuminance());
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  static bool _isReadable(Color color, List<Color> on, double ratio) =>
      on.every((ground) => contrast(color, ground) >= ratio);

  /// Keeps the hue as long as it can: first only the lightness changes, and
  /// what is still too weak then is mixed with the color of the text.
  static Color _readable(
    Color color, {
    required List<Color> on,
    required Color towards,
    double ratio = 4.6,
  }) {
    final hsl = HSLColor.fromColor(color);
    final end = towards.computeLuminance() > 0.5 ? 0.9 : 0.1;
    for (var i = 0; i <= 50; i++) {
      final lightness = hsl.lightness + (end - hsl.lightness) * i / 50;
      final next = hsl.withLightness(lightness.clamp(0, 1)).toColor();
      if (_isReadable(next, on, ratio)) {
        return next;
      }
    }
    return towards;
  }

  static Color _bestOf(Color on, Color a, Color b, Color c) =>
      [a, b, c].reduce((x, y) => contrast(x, on) >= contrast(y, on) ? x : y);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RealmColors &&
          other.ground == ground &&
          other.brand == brand &&
          other.brandSoft == brandSoft;

  @override
  int get hashCode => Object.hash(ground, brand, brandSoft);
}
