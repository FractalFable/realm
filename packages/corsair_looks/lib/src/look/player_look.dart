import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'border_look.dart';
import 'moment_look.dart';
import 'power.dart';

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
  ocean('Ocean', Color(0xFF1F4E79), Color(0xFF7DB9E6), Color(0xFF1D6FE8)),
  teal('Lagoon', Color(0xFF125A5E), Color(0xFF6CCBCB), Color(0xFF0FA3A3)),
  forest('Forest', Color(0xFF1F5238), Color(0xFF7CC79A), Color(0xFF1FA34A)),
  amber('Amber', Color(0xFF80560F), Color(0xFFF0C36A), Color(0xFFFFC21A)),
  crimson('Crimson', Color(0xFF7A1F2B), Color(0xFFE58A8F), Color(0xFFC4123A)),
  rose('Rose', Color(0xFF7D2D5C), Color(0xFFEB9CCB), Color(0xFFF0288C)),
  violet('Violet', Color(0xFF4A2F7A), Color(0xFFB49BE8), Color(0xFF7B3FF2)),
  slate('Slate', Color(0xFF37424D), Color(0xFFA6B4C2), Color(0xFF8494A3)),
  night('Night', Color(0xFF10141F), Color(0xFF8C9AC2), Color(0xFF3A46C8));

  new(this.label, this.base, this.accent, this.vivid);

  final String label;

  /// Most of the area.
  final Color base;

  /// The lines on it.
  final Color accent;

  /// The same color at full strength, for the whole app.
  final Color vivid;
}

/// The drawn designs.
enum LookPattern {
  shards('Shards', isInk: true),
  impact('Impact', isInk: true),
  splash('Ink splash', isInk: true),
  speed('Speed lines', isInk: true),
  checkers('Checkers', isInk: true),
  torn('Torn paper', isInk: true),
  bigStars('Big stars', isInk: true),
  panels('Comic page', isInk: true),
  waves('Waves'),
  scales('Scales'),
  stars('Stars'),
  compass('Compass'),
  diamonds('Diamonds'),
  rays('Rays'),
  planks('Planks'),
  plain('Plain');

  new(this.label, {this.isInk = false});

  final String label;

  /// Whether it is manga ink, as the app is. Such a one has many parts.
  final bool isInk;
}

/// How the arrow from an attacker to its target looks. The first one is how the
/// app comes.
enum ArrowStyle {
  map('Treasure map'),
  ray('Bright ray'),
  fire('Fire'),
  chevrons('Chevrons'),
  brush('Brush'),
  powerFire('Fireball', .fire),
  powerMagma.of(.magma),
  powerLightning.of(.lightning),
  powerIce.of(.ice),
  powerSmoke.of(.smoke),
  powerSand.of(.sand),
  powerWater.of(.water),
  powerDarkness.of(.darkness),
  powerPoison.of(.poison),
  powerRubber.of(.rubber),
  powerStrings.of(.strings),
  powerSlash.of(.slash),
  powerAura.of(.aura),
  powerQuake.of(.quake),
  powerMetal.of(.metal),
  powerRoom.of(.room),
  powerPetals.of(.petals),
  powerHearts.of(.hearts),
  powerMusic.of(.music);

  new(this._label, [this.power]);
  new of(Power this.power) : _label = null;

  final String? _label;
  String get label => _label ?? power!.label;

  /// The power that it looks like, whose colors it can have.
  final Power? power;

  /// The one with [name], or as the app comes if it is not known.
  static ArrowStyle named(Object? name) => values.asNameMap()[name] ?? .map;
}

/// The colors for [ArrowStyle]. They are brighter than [LookColor], because an
/// arrow lies on top of pictures.
enum ArrowColor {
  red('Red', Color(0xFFFF2A2A), Color(0xFFFFC27A)),
  orange('Orange', Color(0xFFFF8A1F), Color(0xFFFFE0A6)),
  gold('Gold', Color(0xFFFFB938), Color(0xFFFFF0B8)),
  green('Green', Color(0xFF2FD36B), Color(0xFFC9FFB8)),
  turquoise('Turquoise', Color(0xFF1FD6D0), Color(0xFFC4FFF6)),
  blue('Blue', Color(0xFF3B8CFF), Color(0xFFBCE3FF)),
  violet('Violet', Color(0xFFA45CFF), Color(0xFFE6CCFF)),
  pink('Pink', Color(0xFFFF5CB8), Color(0xFFFFD3EC)),
  white('White', Color(0xFFF4F7FA), Color(0xFFFFFFFF)),

  /// Those of the power that the arrow looks like. An arrow that looks like none
  /// is red.
  own('Its own colors', Color(0xFFFF2A2A), Color(0xFFFFC27A));

  new(this.label, this.body, this.light);

  final String label;

  /// Those that every arrow can have.
  static final List<ArrowColor> forAll = [
    for (final color in values)
      if (color != .own) color,
  ];

  /// The color with [name] for an arrow in [style]. One that looks like no power
  /// has no [own] colors: another version of the app can have more powers.
  static ArrowColor named(Object? name, {required ArrowStyle style}) =>
      switch (values.asNameMap()[name]) {
        null => .red,
        .own when style.power == null => .red,
        final color => color,
      };

  /// Most of the arrow.
  final Color body;

  /// What shines in it.
  final Color light;
}

/// How a border glows. The first one is how the app comes.
enum GlowStyle(final String label, [final Power? power]) {
  /// Lights that run around it.
  lights('Running lights'),

  /// Fire all around it.
  flames('Flames'),

  /// Rings of light, stars, and a gleam.
  waves('Waves and stars'),

  fire('Fire', .fire),
  magma('Magma', .magma),
  lightning('Lightning', .lightning),
  ice('Ice', .ice),
  smoke('Smoke', .smoke),
  sand('Sand', .sand),
  water('Water', .water),
  darkness('Darkness', .darkness),
  poison('Poison', .poison),
  rubber('Rubber', .rubber),
  strings('Strings', .strings),
  slash('Sword cuts', .slash),
  aura('Black lightning', .aura),
  quake('Quake', .quake),
  metal('Magnet', .metal),
  room('Room', .room),
  petals('Petals', .petals),
  hearts('Hearts', .hearts),
  music('Music', .music),
}

/// How it looks who has to act, and how that goes over to the other player. The
/// first one is how the app comes.
enum PriorityStyle(final String label) {
  /// Light on the board of the player who acts. The other board is dark.
  spotlight('Spotlight'),

  /// Two sparks burn one border down and draw the other one.
  lights('Light runs over'),

  /// A brush draws the border.
  ink('Ink stroke'),

  /// The border turns over like a page.
  page('Turn the page'),

  /// The border snaps shut in the middle and bursts out on the other side.
  clash('Clash'),

  /// Four corners leap over.
  corners('Corner clamps'),

  /// A cut breaks one border and closes the other one.
  cut('Sword cut'),

  /// The border burns.
  fire('Fire'),

  /// Two lines slide over.
  lines('Sliding lines'),
}

/// Which shape the glow has around a card that can block. The first one is how
/// the app comes.
enum BlockShape(final String label) {
  /// A shield as large as the card.
  shield('Shield'),

  /// The card itself, as for everything else that waits.
  card('Like other cards'),
}

/// What rises over a card while the player can use it. The first one is how the
/// app comes.
enum SparkStyle(final String label) {
  /// Embers, leaves, bubbles, stars, smoke, or lightning.
  colors('By card color'),

  /// Stars and lights with tails.
  magic('Rising magic'),

  /// Ribbons of light that wind around the card.
  ribbons('Ribbons of light'),
}

/// What a sign on a card says.
enum CardSign {
  /// It can take Energy.
  energy,

  /// It can be used as a Counter.
  counter,

  /// It can be chosen, or a question is about it.
  target,
  block,
  chosen;

  /// How it can look. The first one is how the app comes.
  List<SignStyle> get styles => [
    for (final style in SignStyle.values)
      if (style.sign == this) style,
  ];
}

/// The designs of the signs on cards.
enum SignStyle(final CardSign sign, final String label) {
  stickerEnergy(.energy, 'Sticker'),
  cutEnergy(.energy, 'Ink cut'),
  rogerEnergy(.energy, 'Jolly Roger'),

  /// The letters of [EnergyGiving.boom].
  letters(.energy, 'Boom!!'),

  /// The same letters in black on white, with lines that point at them.
  print(.energy, 'Black and white'),

  /// The picture that the operator has for Energy. Only where there is one.
  picture(.energy, 'As on the card'),
  coin(.energy, 'Gold coin'),
  berry(.energy, 'Swirl berry'),
  bolt(.energy, 'Lightning'),

  stickerCounter(.counter, 'Sticker'),
  cutCounter(.counter, 'Ink cut'),
  rogerCounter(.counter, 'Jolly Roger'),

  /// Along the left edge of the card.
  edge(.counter, 'Red edge'),
  burst(.counter, 'Burst'),
  seal(.counter, 'Red circle'),

  stickerTarget(.target, 'Sticker'),
  cutTarget(.target, 'Ink cut'),
  rogerTarget(.target, 'Jolly Roger'),
  crosshair(.target, 'Crosshair'),
  bullseye(.target, 'Bullseye'),
  cross(.target, 'Red cross'),
  arrow(.target, 'Arrow'),

  stickerBlock(.block, 'Sticker'),
  cutBlock(.block, 'Ink cut'),
  rogerBlock(.block, 'Jolly Roger'),
  shield(.block, 'Shield'),
  roundShield(.block, 'Round shield'),
  crest(.block, 'Crest'),

  stickerChosen(.chosen, 'Sticker'),
  cutChosen(.chosen, 'Ink cut'),
  rogerChosen(.chosen, 'Jolly Roger'),
  check(.chosen, 'Check mark'),
  stamp(.chosen, 'Green stamp'),
  star(.chosen, 'Gold star'),
}

/// The designs of the labels on cards, such as of a new keyword.
enum LabelStyle(final String label) {
  sticker('Sticker'),
  cut('Ink cut'),
  roger('Jolly Roger'),
  plain('Plain'),
}

/// Designs of all signs and labels that belong together. The first one is how
/// the app comes.
enum SignSet(
  final String label,
  final LabelStyle labels,
  final List<SignStyle> styles,
) {
  sticker('Sticker', .sticker, [
    .stickerEnergy,
    .stickerCounter,
    .stickerTarget,
    .stickerBlock,
    .stickerChosen,
  ]),
  cut('Ink cut', .cut, [
    .cutEnergy,
    .cutCounter,
    .cutTarget,
    .cutBlock,
    .cutChosen,
  ]),
  roger('Jolly Roger', .roger, [
    .rogerEnergy,
    .rogerCounter,
    .rogerTarget,
    .rogerBlock,
    .rogerChosen,
  ]),

  /// What the app had at first.
  classic('Classic', .plain, [.letters, .edge, .crosshair, .shield, .check]),
}

typedef _Json = Map<String, Object?>;

/// How a playmat or a sleeve looks. Where there is none, it looks as the app
/// comes.
@immutable
sealed class const LookDesign() {
  static LookDesign? _read(Object? json) => switch (json) {
    {'picture': final String id} => OwnPicture(id),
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
final class const OwnPicture(final String id) extends LookDesign {
  @override
  _Json _toJson() => {'picture': id};

  @override
  bool operator ==(Object other) => other is OwnPicture && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// A picture of another player, which came with an online match. The device does
/// not keep it.
final class const SharedPicture(final Uint8List file, final PictureCrop crop)
    extends LookDesign {
  @override
  _Json _toJson() => const {};

  @override
  bool operator ==(Object other) =>
      other is SharedPicture &&
      identical(other.file, file) &&
      other.crop == crop;

  @override
  int get hashCode => Object.hash(identityHashCode(file), crop);
}

/// Which part of an own picture shows. The picture always fills its place,
/// whose shape is another one on each screen, so this says only what is in the
/// middle and how close it is.
@immutable
class const PictureCrop({
  /// The middle of the part, from the left at 0 to the right at 1.
  final double x = 0.5,

  /// The middle of the part, from the top at 0 to the bottom at 1.
  final double y = 0.5,

  /// How much larger the picture is than it has to be, up to [maxZoom].
  final double zoom = 1,
}) {
  /// Reads what [toJson] wrote. What is damaged is left as it comes.
  factory fromJson(Object? json) {
    double read(String name, double min, double max, double other) =>
        switch (json) {
          final _Json json => switch (json[name]) {
            final num value when value.isFinite => value.toDouble().clamp(
              min,
              max,
            ),
            _ => other,
          },
          _ => other,
        };
    return PictureCrop(
      x: read('x', 0, 1, 0.5),
      y: read('y', 0, 1, 0.5),
      zoom: read('zoom', 1, maxZoom, 1),
    );
  }

  /// Closer than this, it is only a blur.
  static const double maxZoom = 4;

  Map<String, Object?> toJson() => {'x': x, 'y': y, 'zoom': zoom};

  /// The part of a picture of the size [picture] that fills [room].
  Rect partOf(Size picture, Size room) {
    final scale =
        math.max(room.width / picture.width, room.height / picture.height) *
        zoom;
    final seen = room / scale;
    // It ends where the picture ends.
    double start(double middle, double whole, double part) =>
        (middle * whole - part / 2).clamp(0, math.max(0, whole - part));
    return Offset(
          start(x, picture.width, seen.width),
          start(y, picture.height, seen.height),
        ) &
        seen;
  }

  /// The same part, but with a middle that [room] can really have. From there,
  /// each step to the side shows.
  PictureCrop within(Size picture, Size room) {
    final middle = partOf(picture, room).center;
    return copyWith(
      x: middle.dx / picture.width,
      y: middle.dy / picture.height,
    );
  }

  PictureCrop copyWith({double? x, double? y, double? zoom}) => PictureCrop(
    x: x ?? this.x,
    y: y ?? this.y,
    zoom: (zoom ?? this.zoom).clamp(1, maxZoom),
  );

  @override
  bool operator ==(Object other) =>
      other is PictureCrop &&
      other.x == x &&
      other.y == y &&
      other.zoom == zoom;

  @override
  int get hashCode => Object.hash(x, y, zoom);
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

/// What the player has chosen for one Leader, which shows on whichever side
/// plays it.
@immutable
class const LeaderLook({
  final SideLook side = const SideLook(),

  /// The arrow of the attacks from its side.
  final ArrowStyle arrow = .map,

  /// The color of [arrow] when it is on its target.
  final ArrowColor arrowColor = .red,
}) {
  factory _read(_Json json) {
    final arrow = ArrowStyle.named(json['arrow']);
    return LeaderLook(
      side: SideLook._read(json['side']),
      arrow: arrow,
      arrowColor: .named(json['arrowColor'], style: arrow),
    );
  }

  _Json _toJson() => {
    'side': side._toJson(),
    'arrow': arrow.name,
    'arrowColor': arrowColor.name,
  };

  /// The same with an arrow in [style]. One that looks like a power begins with
  /// the colors of it, and the others have none of their own.
  LeaderLook withArrow(ArrowStyle style) => copyWith(
    arrow: style,
    arrowColor: style.power == null
        ? (arrowColor == .own ? .red : arrowColor)
        : (arrow.power == null ? .own : arrowColor),
  );

  LeaderLook copyWith({
    SideLook? side,
    ArrowStyle? arrow,
    ArrowColor? arrowColor,
  }) => LeaderLook(
    side: side ?? this.side,
    arrow: arrow ?? this.arrow,
    arrowColor: arrowColor ?? this.arrowColor,
  );

  @override
  bool operator ==(Object other) =>
      other is LeaderLook &&
      other.side == side &&
      other.arrow == arrow &&
      other.arrowColor == arrowColor;

  @override
  int get hashCode => Object.hash(side, arrow, arrowColor);
}

/// Where everything of a match is on a wide page.
enum TableLayout(final String label, final String note) {
  /// Each side is one row as wide as the page, so that the cards are as large as
  /// they can be.
  wide('Large cards', 'Each side is one row across the whole screen'),

  /// As on a real table: each side is a mat in the middle, with a place for
  /// everything. The hand is on the left, and the log on the right.
  playmats(
    'Playmats',
    'Two mats as on a real table, your hand on the left, and the log always '
        'open on the right',
  ),
}

/// How the player gives Energy to a card.
enum EnergyGiving(final String label) {
  /// From a pool that looks like the sound a drum makes in a manga.
  boom('Boom!!'),

  /// From a chest in which each coin is one.
  chest('Treasure chest'),

  /// From a fruit of which each berry is one.
  fruit('Swirl fruit'),

  /// With a button, and then with how much on a gauge.
  button('Button');

  /// Whether the player takes Energy into the hand and carries it to a card.
  bool get hasPool => this != .button;
}

/// What is seen when a player gets Energy from its deck, or returns some to it.
enum EnergyMoveStyle(final String label) {
  /// The Energy at the edge of the table bursts, or goes dark.
  bang('Bang'),

  /// Large letters slam across the side of the player, or are cut in two.
  board('Across the board'),

  /// The deck of Energy slides in, and the cards move out of it or back.
  deck('From its deck'),
}

/// What the player does with a tap on a card, and may want to confirm.
enum TapChoice {
  /// Uses a card of the hand as a Counter.
  counter,

  /// Plays a card of the hand.
  play,

  /// Attacks a card, once the attacker is chosen.
  attack,
  block,

  /// Lets a Character leave a full board.
  makeRoom,

  /// Chooses the one card on the table or in the hand that an effect asks for.
  target,

  /// Takes one of the cards that an effect shows, such as from the deck.
  search,

  /// Chooses the one card that an effect asks for from where no card can be
  /// tapped, such as the trash.
  elsewhere,

  /// Chooses more than one card, wherever they are.
  several;

  /// Those for which one tap is enough as the app comes.
  static const Set<TapChoice> oneTapAtFirst = {
    .attack,
    .block,
    .makeRoom,
    .target,
  };
}

/// All that the player has chosen about how the app looks, and how a table is
/// used.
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

  /// Where everything is on a wide page.
  final TableLayout layout = .wide,

  /// Whether places without a card can be seen.
  final bool showsPlaces = true,

  /// Whether the own pictures of other players can be seen in online matches.
  final bool showsOthersPictures = true,

  /// The arrow of the attacks from the side of [mine].
  final ArrowStyle arrow = .map,

  /// The color of [arrow] when it is on its target.
  final ArrowColor arrowColor = .red,

  /// The arrow of the attacks from the side of [theirs], and its color.
  final ArrowStyle theirArrow = .map,
  final ArrowColor theirArrowColor = .red,

  /// The Leaders with a look of their own, by [leaderNumber]. It takes the place
  /// of that of the side on which the Leader is.
  final Map<String, LeaderLook> leaders = const {},

  /// Whether an arrow goes over the bar with the powers of the battle. Else it
  /// goes below, so that they can always be read.
  final bool isArrowAbove = false,

  /// The color of an arrow while the player looks for a target.
  final ArrowColor aimColor = .gold,

  /// The borders that the player has changed. [borderOf] has all of them.
  final Map<BorderPlace, BorderLook> borders = const {},

  /// The shape of the border around a card that can block.
  final BlockShape blockShape = .shield,

  /// Whether a card that can block has a sign, too. Its label says it already.
  final bool showsBlockSign = false,

  /// How it looks who has to act.
  final PriorityStyle priority = .spotlight,

  /// The particles over a card that the player can use.
  final SparkStyle sparks = .colors,

  /// The designs of signs on cards, where it is not the first one of a sign.
  final Map<CardSign, SignStyle> signs = const {},

  /// The design of the labels on cards.
  final LabelStyle labels = .sticker,

  /// How Energy is given on a table with room for a pool.
  final EnergyGiving energyGiving = .boom,

  /// Whether the wheel of the mouse takes Energy from the pool and puts it back,
  /// over the pool and over a card that can get it.
  final bool scrollsEnergy = true,

  /// How it looks when either player gets or returns Energy.
  final EnergyMoveStyle energyMoves = .bang,

  /// How what cards do looks, where it is not [MomentStyle.plain].
  final Map<CardMoment, MomentStyle> moments = const {},

  /// Those for which one tap is enough. The others have to be confirmed.
  final Set<TapChoice> oneTap = TapChoice.oneTapAtFirst,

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
    layout: TableLayout.values.asNameMap()[json['layout']] ?? .wide,
    showsPlaces: json['places'] != false,
    showsOthersPictures: json['othersPictures'] != false,
    arrow: .named(json['arrow']),
    arrowColor: .named(json['arrowColor'], style: .named(json['arrow'])),
    // There was one arrow for both sides before.
    theirArrow: .named(json['theirArrow'] ?? json['arrow']),
    theirArrowColor: .named(
      json['theirArrowColor'] ?? json['arrowColor'],
      style: .named(json['theirArrow'] ?? json['arrow']),
    ),
    leaders: {
      if (json['leaders'] case final _Json leaders)
        for (final MapEntry(:key, :value) in leaders.entries)
          if (value case final _Json value) key: LeaderLook._read(value),
    },
    isArrowAbove: json['arrowAbove'] == true,
    aimColor: switch (ArrowColor.values.asNameMap()[json['aimColor']]) {
      null || .own => .gold,
      final color => color,
    },
    borders: _readBorders(json),
    blockShape: BlockShape.values.asNameMap()[json['blockShape']] ?? .shield,
    showsBlockSign: json['blockSign'] == true,
    priority: PriorityStyle.values.asNameMap()[json['priority']] ?? .spotlight,
    sparks: SparkStyle.values.asNameMap()[json['sparks']] ?? .colors,
    signs: {
      if (json['signs'] case final _Json kept)
        for (final sign in CardSign.values)
          for (final style in sign.styles.skip(1))
            if (style.name == kept[sign.name]) sign: style,
    },
    labels: LabelStyle.values.asNameMap()[json['labels']] ?? .sticker,
    energyGiving:
        EnergyGiving.values.asNameMap()[json['energyGiving']] ?? .boom,
    scrollsEnergy: json['scrollsEnergy'] != false,
    energyMoves:
        EnergyMoveStyle.values.asNameMap()[json['energyMoves']] ?? .bang,
    moments: {
      if (json['moments'] case final _Json kept)
        for (final moment in CardMoment.values)
          if (MomentStyle.values.asNameMap()[kept[moment.name]]
              case final style? when style != .plain)
            moment: style,
    },
    oneTap: {
      for (final choice in TapChoice.values)
        if (switch (json['oneTap']) {
          final Map<String, Object?> kept when kept[choice.name] is bool =>
            kept[choice.name] == true,
          _ => TapChoice.oneTapAtFirst.contains(choice),
        })
          choice,
    },
    appColor: LookColor.values.asNameMap()[json['appColor']],
    brightness: Brightness.values.asNameMap()[json['brightness']],
  );

  static Map<BorderPlace, BorderLook> _readBorders(_Json json) {
    final kept = switch (json['borders']) {
      final _Json borders => borders,
      // Before, only what waits had a choice, and only of its style.
      _ => {
        BorderPlace.waiting.name: {'style': json['glow']},
      },
    };
    return {
      for (final place in BorderPlace.values)
        if (BorderLook.fromJson(kept[place.name], place) case final look
            when look != place.standard)
          place: look,
    };
  }

  static const int maxStrength = 10;

  Map<String, Object?> toJson() => {
    'mine': mine._toJson(),
    'theirs': theirs._toJson(),
    'oneMat': isOneMat,
    'matStrength': matStrength,
    'layout': layout.name,
    'places': showsPlaces,
    'othersPictures': showsOthersPictures,
    'arrow': arrow.name,
    'arrowColor': arrowColor.name,
    'theirArrow': theirArrow.name,
    'theirArrowColor': theirArrowColor.name,
    if (leaders.isNotEmpty)
      'leaders': {
        for (final MapEntry(:key, :value) in leaders.entries)
          key: value._toJson(),
      },
    'arrowAbove': isArrowAbove,
    'aimColor': aimColor.name,
    'borders': {
      for (final MapEntry(key: place, value: look) in borders.entries)
        place.name: look.toJson(),
    },
    'blockShape': blockShape.name,
    'blockSign': showsBlockSign,
    'priority': priority.name,
    'sparks': sparks.name,
    'signs': {
      for (final MapEntry(key: sign, value: style) in signs.entries)
        sign.name: style.name,
    },
    'labels': labels.name,
    'energyGiving': energyGiving.name,
    'scrollsEnergy': scrollsEnergy,
    'energyMoves': energyMoves.name,
    'moments': {
      for (final MapEntry(key: moment, value: style) in moments.entries)
        moment.name: style.name,
    },
    'oneTap': {
      for (final choice in TapChoice.values) choice.name: isOneTap(choice),
    },
    'appColor': ?appColor?.name,
    'brightness': ?brightness?.name,
  };

  /// How much of the color of the table lies over a mat, from 0 to 1.
  double get veil => (maxStrength - matStrength) * 0.08;

  /// How [moment] looks.
  MomentStyle momentStyle(CardMoment moment) => moments[moment] ?? .plain;

  /// The same with [style] for each of [changed].
  PlayerLook withMoments(Iterable<CardMoment> changed, MomentStyle style) =>
      copyWith(
        moments: {
          for (final moment in CardMoment.values)
            if (changed.contains(moment) ? style : momentStyle(moment)
                case final style when style != .plain)
              moment: style,
        },
      );

  /// How [sign] looks.
  SignStyle signOf(CardSign sign) => signs[sign] ?? sign.styles.first;

  /// The same with [style] for its sign.
  PlayerLook withSign(SignStyle style) => copyWith(
    signs: {
      for (final sign in CardSign.values)
        if (sign == style.sign ? style : signs[sign] case final style?
            when style != sign.styles.first)
          sign: style,
    },
  );

  /// The set that all signs and labels are of, or `null` if they are mixed.
  SignSet? get signSet => SignSet.values
      .where((set) => set.labels == labels && set.styles.every(_has))
      .firstOrNull;

  bool _has(SignStyle style) => signOf(style.sign) == style;

  /// The same with all signs and labels of [set].
  PlayerLook withSet(SignSet set) => set.styles
      .fold(this, (look, style) => look.withSign(style))
      .copyWith(labels: set.labels);

  /// Whether a tap for [choice] counts at once.
  bool isOneTap(TapChoice choice) => oneTap.contains(choice);

  /// The same with another answer to [isOneTap] for [choice].
  PlayerLook withTap(TapChoice choice, {required bool isOneTap}) => copyWith(
    oneTap: {
      for (final other in TapChoice.values)
        if (other == choice ? isOneTap : this.isOneTap(other)) other,
    },
  );

  /// How the border of [place] looks.
  BorderLook borderOf(BorderPlace place) => borders[place] ?? place.standard;

  /// The same with [look] as the border of [place].
  PlayerLook withBorder(BorderPlace place, BorderLook look) => copyWith(
    borders: {
      for (final MapEntry(:key, :value) in borders.entries)
        if (key != place) key: value,
      if (look != place.standard) place: look,
    },
  );

  SideLook side({required bool isMine}) => isMine ? mine : theirs;

  /// The arrow of the attacks from one side.
  ArrowStyle arrowOf({required bool isMine}) => isMine ? arrow : theirArrow;

  /// The color of [arrowOf] when it is on its target.
  ArrowColor arrowColorOf({required bool isMine}) =>
      isMine ? arrowColor : theirArrowColor;

  /// The same with another arrow or color of it for one side.
  PlayerLook withArrow({
    required bool isMine,
    ArrowStyle? style,
    ArrowColor? color,
  }) => isMine
      ? copyWith(arrow: style, arrowColor: color)
      : copyWith(theirArrow: style, theirArrowColor: color);

  /// The same with [look] on one side.
  PlayerLook withSide(SideLook look, {required bool isMine}) =>
      isMine ? copyWith(mine: look) : copyWith(theirs: look);

  /// The number of the Leader [cardId] in [leaders]. A changed copy of a card,
  /// such as in a voyage, has that of the printed one.
  static String leaderNumber(String cardId) =>
      cardId.split('+').first.toUpperCase();

  /// What one side gets by itself, without what [leaders] has for its Leader.
  LeaderLook sideLook({required bool isMine}) => LeaderLook(
    side: side(isMine: isMine),
    arrow: arrowOf(isMine: isMine),
    arrowColor: arrowColorOf(isMine: isMine),
  );

  /// The same with all of [look] on one side.
  PlayerLook withSideLook(LeaderLook look, {required bool isMine}) => withSide(
    look.side,
    isMine: isMine,
  ).withArrow(isMine: isMine, style: look.arrow, color: look.arrowColor);

  /// The same with the look of the Leader [cardId] on one side, if it has one.
  PlayerLook playing(String cardId, {required bool isMine}) =>
      switch (leaders[leaderNumber(cardId)]) {
        final look? => withSideLook(look, isMine: isMine),
        null => this,
      };

  /// The same with [look] for the Leader [number], or without one if `null`.
  PlayerLook withLeader(String number, LeaderLook? look) => copyWith(
    leaders: look == null
        ? ({...leaders}..remove(number))
        : {...leaders, number: look},
  );

  /// Every own picture that something has.
  Iterable<OwnPicture> get ownPictures => [
    mine,
    theirs,
    for (final leader in leaders.values) leader.side,
  ].expand((side) => [side.mat, side.sleeve]).whereType();

  /// The same without the picture [id].
  PlayerLook without(String id) {
    SideLook clean(SideLook side) {
      LookDesign? keep(LookDesign? design) =>
          design is OwnPicture && design.id == id ? null : design;
      return SideLook(mat: keep(side.mat), sleeve: keep(side.sleeve));
    }

    return copyWith(
      mine: clean(mine),
      theirs: clean(theirs),
      leaders: {
        for (final MapEntry(:key, :value) in leaders.entries)
          key: value.copyWith(side: clean(value.side)),
      },
    );
  }

  PlayerLook copyWith({
    SideLook? mine,
    SideLook? theirs,
    bool? isOneMat,
    int? matStrength,
    TableLayout? layout,
    bool? showsPlaces,
    bool? showsOthersPictures,
    ArrowStyle? arrow,
    ArrowColor? arrowColor,
    ArrowStyle? theirArrow,
    ArrowColor? theirArrowColor,
    Map<String, LeaderLook>? leaders,
    bool? isArrowAbove,
    ArrowColor? aimColor,
    Map<BorderPlace, BorderLook>? borders,
    BlockShape? blockShape,
    bool? showsBlockSign,
    PriorityStyle? priority,
    SparkStyle? sparks,
    Map<CardSign, SignStyle>? signs,
    LabelStyle? labels,
    EnergyGiving? energyGiving,
    bool? scrollsEnergy,
    EnergyMoveStyle? energyMoves,
    Map<CardMoment, MomentStyle>? moments,
    Set<TapChoice>? oneTap,
    LookColor? Function()? appColor,
    Brightness? Function()? brightness,
  }) => PlayerLook(
    mine: mine ?? this.mine,
    theirs: theirs ?? this.theirs,
    isOneMat: isOneMat ?? this.isOneMat,
    matStrength: matStrength ?? this.matStrength,
    layout: layout ?? this.layout,
    showsPlaces: showsPlaces ?? this.showsPlaces,
    showsOthersPictures: showsOthersPictures ?? this.showsOthersPictures,
    arrow: arrow ?? this.arrow,
    arrowColor: arrowColor ?? this.arrowColor,
    theirArrow: theirArrow ?? this.theirArrow,
    theirArrowColor: theirArrowColor ?? this.theirArrowColor,
    leaders: leaders ?? this.leaders,
    isArrowAbove: isArrowAbove ?? this.isArrowAbove,
    aimColor: aimColor ?? this.aimColor,
    borders: borders ?? this.borders,
    blockShape: blockShape ?? this.blockShape,
    showsBlockSign: showsBlockSign ?? this.showsBlockSign,
    priority: priority ?? this.priority,
    sparks: sparks ?? this.sparks,
    signs: signs ?? this.signs,
    labels: labels ?? this.labels,
    energyGiving: energyGiving ?? this.energyGiving,
    scrollsEnergy: scrollsEnergy ?? this.scrollsEnergy,
    energyMoves: energyMoves ?? this.energyMoves,
    moments: moments ?? this.moments,
    oneTap: oneTap ?? this.oneTap,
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
      other.layout == layout &&
      other.showsPlaces == showsPlaces &&
      other.showsOthersPictures == showsOthersPictures &&
      other.arrow == arrow &&
      other.arrowColor == arrowColor &&
      other.theirArrow == theirArrow &&
      other.theirArrowColor == theirArrowColor &&
      mapEquals(other.leaders, leaders) &&
      other.isArrowAbove == isArrowAbove &&
      other.aimColor == aimColor &&
      mapEquals(other.borders, borders) &&
      other.blockShape == blockShape &&
      other.showsBlockSign == showsBlockSign &&
      other.priority == priority &&
      other.sparks == sparks &&
      mapEquals(other.signs, signs) &&
      other.labels == labels &&
      other.energyGiving == energyGiving &&
      other.scrollsEnergy == scrollsEnergy &&
      other.energyMoves == energyMoves &&
      mapEquals(other.moments, moments) &&
      setEquals(other.oneTap, oneTap) &&
      other.appColor == appColor &&
      other.brightness == brightness;

  @override
  int get hashCode => Object.hashAll([
    mine,
    theirs,
    isOneMat,
    matStrength,
    layout,
    showsPlaces,
    showsOthersPictures,
    arrow,
    arrowColor,
    theirArrow,
    theirArrowColor,
    Object.hashAllUnordered([...leaders.keys, ...leaders.values]),
    isArrowAbove,
    aimColor,
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in borders.entries)
        Object.hash(key, value),
    ]),
    blockShape,
    showsBlockSign,
    priority,
    sparks,
    Object.hashAllUnordered(signs.values),
    labels,
    energyGiving,
    scrollsEnergy,
    energyMoves,
    Object.hashAllUnordered([
      for (final MapEntry(:key, :value) in moments.entries)
        Object.hash(key, value),
    ]),
    Object.hashAllUnordered(oneTap),
    appColor,
    brightness,
  ]);
}
