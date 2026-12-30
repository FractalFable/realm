import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'plates.dart';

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
    required this.splash,
    required this.shard,
    required this.onSplash,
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
  factory RealmColors.of(
    Color brand,
    Brightness brightness, {
    RealmFinish finish = .leaf,
  }) {
    final own = brand.withValues(alpha: 1);
    final base = switch ((finish, brightness)) {
      (.leaf, .light) => _light,
      (.leaf, .dark) => _dark,
      (.ink, .light) => _inkLight._tinted(own),
      (.ink, .dark) => _inkDark._tinted(own),
    };
    final grounds = [
      ...[base.ground, base.surface, base.raised, base.sunken],
      ...[base.leafSoft, base.emberSoft, base.dangerSoft],
    ];
    final splash = finish == .leaf ? null : _splash(own, base.surface);
    final shard = splash == null ? base.ground : _shard(splash, base);
    final readable = _readable(own, on: [...grounds, shard], towards: base.ink);
    final soft = Color.lerp(
      base.surface,
      own,
      brightness == .light ? 0.16 : 0.3,
    )!;
    final onBrand = _bestOf(readable, base.raised, base.ground, base.ink);
    // On ink, words of these colors may lie on a shard.
    Color onPage(Color color) => finish == .leaf
        ? color
        : _readable(color, on: [...grounds.take(4), shard], towards: base.ink);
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
      onBrand: onBrand,
      splash: splash ?? readable,
      shard: shard,
      onSplash: finish == .leaf
          ? onBrand
          : contrast(_white, splash!) >= 4.5
          ? _white
          : _bestOf(splash, _white, _ink, _ink),
      brandSoft: soft,
      onBrandSoft: _readable(own, on: [soft], towards: base.ink, ratio: 7),
      leaf: onPage(base.leaf),
      leafSoft: base.leafSoft,
      onLeafSoft: base.onLeafSoft,
      ember: onPage(base.ember),
      emberSoft: base.emberSoft,
      onEmberSoft: base.onEmberSoft,
      danger: onPage(base.danger),
      onDanger: base.onDanger,
      dangerSoft: base.dangerSoft,
      onDangerSoft: base.onDangerSoft,
      rare: onPage(base.rare),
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
    splash: moss,
    shard: Color(0xFFE8EFE9),
    onSplash: Color(0xFFFFFFFF),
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
    splash: moss,
    shard: Color(0xFF0D1816),
    onSplash: Color(0xFFFFFFFF),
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

  /// A printed page.
  static const _inkLight = RealmColors._(
    ground: Color(0xFFF0EAE0),
    surface: Color(0xFFFFFDF9),
    raised: Color(0xFFFFFFFF),
    sunken: Color(0xFFE4DBCF),
    ink: Color(0xFF14090A),
    inkSoft: Color(0xFF3D3033),
    line: Color(0xFFC7BAB0),
    lineStrong: Color(0xFF3A2C2F),
    brand: moss,
    onBrand: Color(0xFFFFFFFF),
    splash: moss,
    shard: Color(0xFFF0EAE0),
    onSplash: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFCFE4D5),
    onBrandSoft: Color(0xFF12402A),
    leaf: Color(0xFF1C6532),
    leafSoft: Color(0xFFC9EFCD),
    onLeafSoft: Color(0xFF0F4420),
    ember: Color(0xFF7A4A00),
    emberSoft: Color(0xFFFFE58A),
    onEmberSoft: Color(0xFF453000),
    danger: Color(0xFFAE1F17),
    onDanger: Color(0xFFFFFFFF),
    dangerSoft: Color(0xFFFFD9D3),
    onDangerSoft: Color(0xFF6B1711),
    rare: Color(0xFFA81C80),
    night: Color(0xFF14090A),
    onNight: Color(0xFFFFFFFF),
  );

  /// The same page, all in ink.
  static const _inkDark = RealmColors._(
    // Pure black: an OLED screen turns off there, and nothing shows where the
    // page ends and the bar with the clock begins.
    ground: Color(0xFF000000),
    surface: Color(0xFF1B1316),
    raised: Color(0xFF20171A),
    sunken: Color(0xFF30252A),
    ink: Color(0xFFFFFBF7),
    inkSoft: Color(0xFFCFC2C5),
    line: Color(0xFF50424A),
    lineStrong: Color(0xFFA5959C),
    brand: moss,
    onBrand: Color(0xFF14090A),
    splash: moss,
    shard: Color(0xFF000000),
    onSplash: Color(0xFFFFFFFF),
    brandSoft: Color(0xFF234A36),
    onBrandSoft: Color(0xFFC4EBCF),
    leaf: Color(0xFF7FE08A),
    leafSoft: Color(0xFF16351D),
    onLeafSoft: Color(0xFFBDF5C4),
    ember: Color(0xFFFFD23C),
    emberSoft: Color(0xFF3B2D08),
    onEmberSoft: Color(0xFFFFE9A0),
    danger: Color(0xFFFF8A7D),
    onDanger: Color(0xFF2C0704),
    dangerSoft: Color(0xFF481511),
    onDangerSoft: Color(0xFFFFD2CB),
    rare: Color(0xFFFF8AD8),
    night: Color(0xFFFFFFFF),
    onNight: Color(0xFF14090A),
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

  /// The operator's color at its strongest, for large areas and for what has to
  /// be seen first. Text in this color may be hard to read.
  final Color splash;

  /// The largest shapes behind a page of ink. All text of a page can be read on
  /// it. The [ground] where the app has none.
  final Color shard;

  /// On [splash].
  final Color onSplash;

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

  /// The same page and ink with a hint of the hue of [own], so that a page
  /// belongs to its color. How light each color is does not change.
  RealmColors _tinted(Color own) {
    final HSLColor(:hue, :saturation) = HSLColor.fromColor(own);
    // Gray has no hue of its own.
    final strength = math.min(1, saturation * 2);
    Color tint(Color color) {
      final hsl = HSLColor.fromColor(color);
      return hsl
          .withHue(hue)
          .withSaturation(hsl.saturation * strength)
          .toColor();
    }

    return RealmColors._(
      ground: tint(ground),
      surface: tint(surface),
      raised: tint(raised),
      sunken: tint(sunken),
      ink: tint(ink),
      inkSoft: tint(inkSoft),
      line: tint(line),
      lineStrong: tint(lineStrong),
      brand: brand,
      onBrand: onBrand,
      splash: splash,
      shard: shard,
      onSplash: onSplash,
      brandSoft: brandSoft,
      onBrandSoft: onBrandSoft,
      leaf: leaf,
      leafSoft: leafSoft,
      onLeafSoft: onLeafSoft,
      ember: ember,
      emberSoft: emberSoft,
      onEmberSoft: onEmberSoft,
      danger: danger,
      onDanger: onDanger,
      dangerSoft: dangerSoft,
      onDangerSoft: onDangerSoft,
      rare: rare,
      night: tint(night),
      onNight: tint(onNight),
    );
  }

  /// [color] as it is, if it stands out from [ground] and there is a color that
  /// can be read on it.
  static Color _splash(Color color, Color ground) {
    final hsl = HSLColor.fromColor(color);
    for (var i = 0; i <= 50; i++) {
      for (final step in [i, -i]) {
        final lightness = (hsl.lightness + step / 100).clamp(0.0, 1.0);
        final next = hsl.withLightness(lightness).toColor();
        if (contrast(next, ground) >= 3 &&
            math.max(contrast(next, _white), contrast(next, _ink)) >= 4.5) {
          return next;
        }
      }
    }
    return color;
  }

  /// [splash] on the ground of [base], as strong as text on it allows.
  static Color _shard(Color splash, RealmColors base) {
    for (var strength = 0.62; strength > 0; strength -= 0.02) {
      final next = Color.lerp(base.ground, splash, strength)!;
      if (_isReadable(base.inkSoft, [next], 4.5)) return next;
    }
    return base.ground;
  }

  static const _white = Color(0xFFFFFFFF);
  static const _ink = Color(0xFF14090A);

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
