import 'package:flutter/widgets.dart';

/// What a design is for.
enum LookKind {
  /// What the cards lie on.
  mat,

  /// The back of the cards.
  sleeve,
}

/// The colors to choose from.
enum LookColor {
  ocean('Ocean', Color(0xFF1F4E79), Color(0xFF7DB9E6)),
  teal('Lagoon', Color(0xFF125A5E), Color(0xFF6CCBCB)),
  forest('Forest', Color(0xFF1F5238), Color(0xFF7CC79A)),
  amber('Amber', Color(0xFF80560F), Color(0xFFF0C36A)),
  crimson('Crimson', Color(0xFF7A1F2B), Color(0xFFE58A8F)),
  rose('Rose', Color(0xFF7D2D5C), Color(0xFFEB9CCB)),
  violet('Violet', Color(0xFF4A2F7A), Color(0xFFB49BE8)),
  slate('Slate', Color(0xFF37424D), Color(0xFFA6B4C2)),
  night('Night', Color(0xFF10141F), Color(0xFF8C9AC2));

  new(this.label, this.base, this.accent);

  final String label;

  /// Most of the area.
  final Color base;

  /// The lines on it.
  final Color accent;
}

/// The drawn designs.
enum LookPattern {
  waves('Waves'),
  scales('Scales'),
  stars('Stars'),
  compass('Compass'),
  diamonds('Diamonds'),
  rays('Rays'),
  planks('Planks'),
  plain('Plain');

  new(this.label);

  final String label;
}

typedef _Json = Map<String, Object?>;

/// How a playmat or a sleeve looks. Where there is none, it looks as the app
/// comes.
@immutable
sealed class const LookDesign() {
  static LookDesign? _read(Object? json) => switch (json) {
    {'pattern': final String pattern, 'color': final String color} => switch ((
      LookPattern.values.asNameMap()[pattern],
      LookColor.values.asNameMap()[color],
    )) {
      (final pattern?, final color?) => DrawnDesign(pattern, color),
      _ => null, // From a newer version.
    },
    _ => null,
  };

  _Json _toJson();
}

/// One that the app draws.
final class const DrawnDesign(final LookPattern pattern, final LookColor color)
    extends LookDesign {
  @override
  _Json _toJson() => {'pattern': pattern.name, 'color': color.name};

  @override
  bool operator ==(Object other) =>
      other is DrawnDesign && other.pattern == pattern && other.color == color;

  @override
  int get hashCode => Object.hash(pattern, color);
}

/// The designs of one side of the table.
@immutable
class const SideLook({final LookDesign? mat, final LookDesign? sleeve}) {
  factory _read(Object? json) => switch (json) {
    final _Json json => SideLook(
      mat: LookDesign._read(json['mat']),
      sleeve: LookDesign._read(json['sleeve']),
    ),
    _ => const SideLook(),
  };

  LookDesign? operator [](LookKind kind) => switch (kind) {
    .mat => mat,
    .sleeve => sleeve,
  };

  /// The same with [design] as its [kind].
  SideLook change(LookKind kind, LookDesign? design) => switch (kind) {
    .mat => SideLook(mat: design, sleeve: sleeve),
    .sleeve => SideLook(mat: mat, sleeve: design),
  };

  _Json _toJson() => {'mat': ?mat?._toJson(), 'sleeve': ?sleeve?._toJson()};

  @override
  bool operator ==(Object other) =>
      other is SideLook && other.mat == mat && other.sleeve == sleeve;

  @override
  int get hashCode => Object.hash(mat, sleeve);
}

/// All that the player has chosen about how the app looks.
@immutable
class const PlayerLook({
  /// The side at the bottom of the table.
  final SideLook mine = const SideLook(),

  /// The side at the top.
  final SideLook theirs = const SideLook(),

  /// Whether the mat of [mine] lies below both sides.
  final bool isOneMat = false,

  /// How clearly the mats can be seen, up to [maxStrength].
  final int matStrength = 7,

  /// Whether places without a card can be seen.
  final bool showsPlaces = true,
}) {
  /// Reads what [toJson] wrote. What it does not know is left as it comes.
  factory fromJson(Map<String, Object?> json) => PlayerLook(
    mine: SideLook._read(json['mine']),
    theirs: SideLook._read(json['theirs']),
    isOneMat: json['oneMat'] == true,
    matStrength: switch (json['matStrength']) {
      final int strength => strength.clamp(0, maxStrength),
      _ => 7,
    },
    showsPlaces: json['places'] != false,
  );

  static const int maxStrength = 10;

  Map<String, Object?> toJson() => {
    'mine': mine._toJson(),
    'theirs': theirs._toJson(),
    'oneMat': isOneMat,
    'matStrength': matStrength,
    'places': showsPlaces,
  };

  /// How much of the color of the table lies over a mat, from 0 to 1.
  double get veil => (maxStrength - matStrength) * 0.08;

  SideLook side({required bool isMine}) => isMine ? mine : theirs;

  /// The same with [look] on one side.
  PlayerLook withSide(SideLook look, {required bool isMine}) =>
      isMine ? copyWith(mine: look) : copyWith(theirs: look);

  PlayerLook copyWith({
    SideLook? mine,
    SideLook? theirs,
    bool? isOneMat,
    int? matStrength,
    bool? showsPlaces,
  }) => PlayerLook(
    mine: mine ?? this.mine,
    theirs: theirs ?? this.theirs,
    isOneMat: isOneMat ?? this.isOneMat,
    matStrength: matStrength ?? this.matStrength,
    showsPlaces: showsPlaces ?? this.showsPlaces,
  );

  @override
  bool operator ==(Object other) =>
      other is PlayerLook &&
      other.mine == mine &&
      other.theirs == theirs &&
      other.isOneMat == isOneMat &&
      other.matStrength == matStrength &&
      other.showsPlaces == showsPlaces;

  @override
  int get hashCode =>
      Object.hash(mine, theirs, isOneMat, matStrength, showsPlaces);
}
