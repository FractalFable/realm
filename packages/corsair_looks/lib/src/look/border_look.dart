import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'player_look.dart';

/// What has a border that the player can choose.
enum BorderPlace(final String label, final String note) {
  /// Everything that waits for an answer of the player.
  waiting('Waiting', 'Around everything that waits for you.'),

  /// Cards of the hand that can be used as a Counter. Without a style, only those
  /// that one tap uses have the bolts.
  counter('Counter', 'Around cards that you can use as a Counter.'),

  /// Cards that can be played, attack, or be chosen.
  usable('Usable', 'Around cards that you can play or use.'),

  /// The Energy that the player holds, which is a card if it has a style.
  energy(
    'In your hand',
    'Around a card at the mouse or finger, for what you hold.',
  );

  /// How it is as the app comes. A style that is `null` is the one that only
  /// this place has.
  BorderLook get standard => switch (this) {
    .waiting => const BorderLook(style: .lights),
    .counter || .usable || .energy => const BorderLook(),
  };

  /// What this place has without a [BorderLook.style], if it can be without.
  String? get plain => switch (this) {
    .waiting => null,
    .counter => 'Short bolts',
    .usable => 'Thin line',
    .energy => 'Loose pieces',
  };
}

/// How the border of a [BorderPlace] looks and moves.
@immutable
class const BorderLook({
  final GlowStyle? style,

  /// `null` for the colors that the style or the place has by itself.
  final ArrowColor? color,

  /// Whether it moves all the time, and not in beats with a rest between them.
  final bool isSteady = false,
}) {
  this : assert(color != ArrowColor.own, 'Its own colors are null.');

  /// Reads what [toJson] wrote for [place]. What it does not know is left as it
  /// comes.
  factory fromJson(Object? json, BorderPlace place) => switch (json) {
    final Map<String, Object?> json => BorderLook(
      style:
          GlowStyle.values.asNameMap()[json['style']] ?? place.standard.style,
      color: _other(ArrowColor.values.asNameMap()[json['color']]),
      isSteady: json['steady'] == true,
    ),
    _ => place.standard,
  };

  Map<String, Object?> toJson() => {
    'style': style?.name,
    'color': color?.name,
    'steady': isSteady,
  };

  BorderLook withStyle(GlowStyle? style) =>
      BorderLook(style: style, color: color, isSteady: isSteady);

  BorderLook withColor(ArrowColor? color) =>
      BorderLook(style: style, color: _other(color), isSteady: isSteady);

  /// Its own colors are no other ones.
  static ArrowColor? _other(ArrowColor? color) => color == .own ? null : color;

  BorderLook steady({required bool isSteady}) =>
      BorderLook(style: style, color: color, isSteady: isSteady);

  @override
  bool operator ==(Object other) =>
      other is BorderLook &&
      other.style == style &&
      other.color == color &&
      other.isSteady == isSteady;

  @override
  int get hashCode => Object.hash(style, color, isSteady);
}
