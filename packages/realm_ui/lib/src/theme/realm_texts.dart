import 'package:flutter/widgets.dart';

/// The two hands that write in Realm: [hand], a calm calligraphy for names and
/// titles, and [sans] for everything that has to be read quickly.
@immutable
class RealmTexts {
  /// Creates the styles in [color], and the quiet ones in [soft].
  const RealmTexts({
    required this.color,
    required this.soft,
    this.isInk = false,
  });

  /// The family of titles. Too ornate for text below 20 pixels.
  static const hand = 'packages/realm_ui/Realm Hand';

  /// The family of titles on a page of ink.
  static const shout = 'packages/realm_ui/Realm Ink';

  /// The family of all other text. Its digits are all as wide.
  static const sans = 'packages/realm_ui/Realm Sans';

  /// The color of most text.
  final Color color;

  /// The color of [small] and [tiny].
  final Color soft;

  /// Whether titles are shouted, as on a page of a manga.
  final bool isInk;

  TextStyle _hand(double size, double height) => TextStyle(
    inherit: false,
    fontFamily: isInk ? shout : hand,
    // The letters are narrow, and need no more room when they are larger.
    fontSize: isInk ? size * 1.25 : size,
    height: isInk ? height * 0.86 : height,
    color: color,
    textBaseline: .alphabetic,
    leadingDistribution: .even,
  );

  TextStyle _sans(
    double size, {
    FontWeight weight = .w400,
    double height = 1.35,
    Color? color,
  }) => TextStyle(
    inherit: false,
    fontFamily: sans,
    fontSize: size,
    height: height,
    fontWeight: weight,
    color: color ?? this.color,
    textBaseline: .alphabetic,
    leadingDistribution: .even,
  );

  /// A single word or number that fills the page.
  TextStyle get display => _hand(40, 1.15);

  /// The title of a page.
  TextStyle get title => _hand(28, 1.2);

  /// The title of a dialog, or of a part of a page.
  TextStyle get heading => _hand(23, 1.25);

  /// A number or a code that has to be read from a step away.
  TextStyle get figure => _sans(22, weight: .w700, height: 1.25);

  /// The name of a card or a row.
  TextStyle get name => _sans(17, weight: .w700, height: 1.3);

  /// Text.
  TextStyle get body => _sans(16);

  /// The text of a control.
  TextStyle get label => _sans(16, weight: isInk ? .w700 : .w500, height: 1.25);

  /// Remarks below something.
  TextStyle get small => _sans(14.5, color: soft);

  /// Labels on small things, such as a badge.
  TextStyle get tiny => _sans(13, weight: .w500, height: 1.25, color: soft);

  @override
  bool operator ==(Object other) =>
      other is RealmTexts &&
      other.color == color &&
      other.soft == soft &&
      other.isInk == isInk;

  @override
  int get hashCode => Object.hash(color, soft, isInk);
}
