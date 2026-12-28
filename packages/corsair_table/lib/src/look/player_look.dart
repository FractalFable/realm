import 'package:flutter/widgets.dart';

/// What a design is for.
enum LookKind {
  /// What the cards lie on.
  mat(maxSide: 1920, maxBytes: 300 * 1024, maxPictures: 3),

  /// The back of the cards.
  sleeve(maxSide: 640, maxBytes: 60 * 1024, maxPictures: 6);

  /// Browsers give an app about 5 million letters. All own pictures together
  /// take a third of that, and the past matches at most 2 million.
  new({
    required this.maxSide,
    required this.maxBytes,
    required this.maxPictures,
  });

  /// How many pixels the longer side of an own picture has at most.
  final int maxSide;

  /// How large the file of an own picture is at most in a browser.
  final int maxBytes;

  /// How many own pictures the player can keep.
  final int maxPictures;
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
    {'picture': final String id} => OwnPicture(
      id,
      part: switch (json['part']) {
        final int part => part.clamp(0, OwnPicture.maxPart),
        _ => OwnPicture.middle,
      },
    ),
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

/// A picture of the player.
final class const OwnPicture(
  final String id, {

  /// Which part can be seen where the picture is too high or too wide, from its
  /// start at 0 to its end at [maxPart].
  final int part = middle,
}) extends LookDesign {
  static const int maxPart = 10;
  static const int middle = 5;

  @override
  _Json _toJson() => {'picture': id, if (part != middle) 'part': part};

  @override
  bool operator ==(Object other) =>
      other is OwnPicture && other.id == id && other.part == part;

  @override
  int get hashCode => Object.hash(id, part);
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

  /// The color of buttons and links, or `null` for that of the operator.
  final LookColor? appColor,

  /// Light or dark, or `null` to follow the device.
  final Brightness? brightness,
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
    appColor: LookColor.values.asNameMap()[json['appColor']],
    brightness: Brightness.values.asNameMap()[json['brightness']],
  );

  static const int maxStrength = 10;

  Map<String, Object?> toJson() => {
    'mine': mine._toJson(),
    'theirs': theirs._toJson(),
    'oneMat': isOneMat,
    'matStrength': matStrength,
    'places': showsPlaces,
    'appColor': ?appColor?.name,
    'brightness': ?brightness?.name,
  };

  /// How much of the color of the table lies over a mat, from 0 to 1.
  double get veil => (maxStrength - matStrength) * 0.08;

  SideLook side({required bool isMine}) => isMine ? mine : theirs;

  /// The same with [look] on one side.
  PlayerLook withSide(SideLook look, {required bool isMine}) =>
      isMine ? copyWith(mine: look) : copyWith(theirs: look);

  /// The same without the picture [id].
  PlayerLook without(String id) {
    SideLook clean(SideLook side) {
      LookDesign? keep(LookDesign? design) =>
          design is OwnPicture && design.id == id ? null : design;
      return SideLook(mat: keep(side.mat), sleeve: keep(side.sleeve));
    }

    return copyWith(mine: clean(mine), theirs: clean(theirs));
  }

  PlayerLook copyWith({
    SideLook? mine,
    SideLook? theirs,
    bool? isOneMat,
    int? matStrength,
    bool? showsPlaces,
    LookColor? Function()? appColor,
    Brightness? Function()? brightness,
  }) => PlayerLook(
    mine: mine ?? this.mine,
    theirs: theirs ?? this.theirs,
    isOneMat: isOneMat ?? this.isOneMat,
    matStrength: matStrength ?? this.matStrength,
    showsPlaces: showsPlaces ?? this.showsPlaces,
    appColor: appColor == null ? this.appColor : appColor(),
    brightness: brightness == null ? this.brightness : brightness(),
  );

  @override
  bool operator ==(Object other) =>
      other is PlayerLook &&
      other.mine == mine &&
      other.theirs == theirs &&
      other.isOneMat == isOneMat &&
      other.matStrength == matStrength &&
      other.showsPlaces == showsPlaces &&
      other.appColor == appColor &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hash(
    mine,
    theirs,
    isOneMat,
    matStrength,
    showsPlaces,
    appColor,
    brightness,
  );
}
