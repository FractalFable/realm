import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../look/card_pictures.dart';
import '../look/design_paint.dart';
import '../look/player_look.dart';
import '../look/player_looks.dart';
import 'ability_labels.dart';
import 'band_mesh.dart';
import 'card_art.dart';
import 'card_sign.dart';
import 'coach.dart';
import 'color_wheel.dart';
import 'counter_mark.dart';
import 'custom_frame.dart';
import 'effect_text.dart';
import 'waiting_ring.dart';

/// Maps a [CardColor] to a decorative banner accent color.
Color cardColorAccent(CardColor color, Brightness brightness) {
  final isDark = brightness == .dark;
  return switch (color) {
    .red => isDark ? const Color(0xFFEF5350) : const Color(0xFFC62828),
    .green => isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32),
    .blue => isDark ? const Color(0xFF42A5F5) : const Color(0xFF1565C0),
    .purple => isDark ? const Color(0xFFAB47BC) : const Color(0xFF6A1B9A),
    .black => isDark ? const Color(0xFF90A4AE) : const Color(0xFF37474F),
    .yellow => isDark ? const Color(0xFFFFCA28) : const Color(0xFFF9A825),
  };
}

/// Short human-readable label for a [CardKeyword].
String cardKeywordLabel(CardKeyword keyword, GameWords words) =>
    keyword == .doubleAttack && !words.keywordNames.containsKey(keyword)
    ? '2x Attack'
    : words.keyword(keyword);

/// What the player can do with a highlighted card: a sign on the card, and
/// words for screen readers.
enum CardCue {
  play(null, 'playable'),
  counter(.counter, 'can defend'),
  attack(null, 'can attack'),
  target(.target, 'legal target'),
  block(.block, 'can block'),
  charge(.energy, 'can take a token'),
  chosen(.chosen),

  /// A question is about it, that something else answers.
  about(.target, 'the card that the question is about');

  const CardCue(this.sign, [this.semantics]);

  /// What can be done at any time of a turn has none, and only a border, so that
  /// the pictures stay free.
  final CardSign? sign;
  final String? semantics;

  /// Whether the match waits for this choice.
  bool get isAsked => sign != null;
}

/// Self-contained board or hand card tile rendered directly from
/// [CardDefinition] and [CardInstance].
class BoardCardTile extends StatelessWidget {
  /// Creates a [BoardCardTile].
  const BoardCardTile({
    required this.definition,
    required this.words,
    this.instance,
    this.effectivePower,
    this.effectiveCost,
    this._counter,
    this.grantedKeywords = const {},
    this.compact = false,
    this.width,
    this.inPlay = false,
    this.cue,
    this.artBuilder,
    this.selected = false,
    this.place,
    this.highlighted = false,
    this.faded = false,
    this.dimmed = false,
    this.lacksEnergy = false,
    this.cannotAttack = false,
    this.inBattle = false,
    this.isWaiting = false,
    this.isAbout = false,
    this.isBlocker = false,
    this.isIdea = false,
    this.isUsedAtOnce = false,
    this.onTap,
    this.onInspect,
    super.key,
  });

  final int? _counter;

  /// What it adds as a Counter now (defaults to what is printed).
  int get counter => _counter ?? definition.counter;

  /// Metadata for the card printing.
  final CardDefinition definition;

  /// What the game calls its parts.
  final GameWords words;

  /// Live match card instance, if rendered in play or hand.
  final CardInstance? instance;

  /// Effective combat power when in play (defaults to base printed power).
  final int? effectivePower;

  /// Effective play cost when in hand (defaults to base printed cost).
  final int? effectiveCost;

  /// Temporary keywords dynamically granted by active modifiers.
  ///
  /// What [definition] says itself (its `ownKeywords`) is not shown as granted
  /// badges.
  final Set<CardKeyword> grantedKeywords;

  /// Whether to use compact dimensions for narrow viewports.
  final bool compact;

  /// Draws the artwork where no [CardArtScope] is above, as in a dialog.
  final CardArtBuilder? artBuilder;

  /// How wide the upright card is, instead of the usual size.
  final double? width;

  /// Whether it lies on the table. What only counts in the hand, such as its
  /// counter, is left out there.
  final bool inPlay;

  /// What the player can do with it, while it is [highlighted].
  final CardCue? cue;

  /// How tall a card is for its width: that of a printed one, so that pictures
  /// of whole cards fit.
  static const ratio = 88 / 63;

  /// How tall a card is that is [width] wide.
  static double heightFor(double width) => (width * ratio).roundToDouble();

  /// Whether this tile is currently selected by the user.
  final bool selected;

  /// Where it stands among several chosen cards, from 1: some effects place
  /// them in the order in which they were chosen.
  final int? place;

  /// Whether this tile is a legal target or highlighted option.
  final bool highlighted;

  /// Whether it steps back, because others are to be chosen from.
  final bool faded;

  /// Whether it is in the hand and cannot be played now, which makes it darker
  /// and greyer than the ones that can.
  final bool dimmed;

  /// Whether there is too little Energy for [effectiveCost], which is red then,
  /// also where only the picture has it otherwise.
  final bool lacksEnergy;

  /// Whether it is a Character that cannot attack in the turn of its player,
  /// such as one that was just played. It gets as grey as a rested one, but
  /// stays upright.
  final bool cannotAttack;

  /// Whether this card is currently participating in an active battle.
  final bool inBattle;

  /// Whether the match waits for an answer about this card, which makes it glow
  /// again and again.
  final bool isWaiting;

  /// Whether a question is about this card, but its answers are elsewhere. It
  /// glows like one that [isWaiting], and has a sign that says why.
  final bool isAbout;

  /// Whether it can block as things stand, which gets a shield.
  final bool isBlocker;

  /// Whether the coach has an idea about it.
  final bool isIdea;

  /// Whether one tap uses it as a Counter for good, without a question. It has a
  /// red border then, because it goes to the trash.
  final bool isUsedAtOnce;

  /// Invoked when the tile is tapped.
  final VoidCallback? onTap;

  /// Invoked on long-press or inspect action to open the Card Inspector.
  final VoidCallback? onInspect;

  /// A card that does nothing is only read.
  Widget _pressable(Widget child) => onTap == null && onInspect == null
      ? ExcludeSemantics(child: child)
      : RealmPressable(
          onPressed: onTap,
          onLongPress: onInspect,
          isButton: onTap != null,
          corners: BorderRadius.circular(10),
          child: ExcludeSemantics(child: child),
        );

  /// One thing for screen readers: what the card is, and what a tap does.
  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: onTap == null && onInspect == null
        ? _card(context, isPointedAt: false)
        : _PointedAt(
            builder: (context, isPointedAt) =>
                _card(context, isPointedAt: isPointedAt),
          ),
  );

  Widget _card(BuildContext context, {required bool isPointedAt}) {
    final colors = context.colors;
    final rested = instance?.rested ?? false;
    final attachedEnergy = instance?.attachedEnergy ?? 0;
    final marks = _Marks(
      definition: definition,
      cost: effectiveCost,
      power: effectivePower,
      counter: counter,
      grantedKeywords: grantedKeywords,
      attachedEnergy: attachedEnergy,
      inPlay: inPlay,
      isBare: _Marks._isBare(context, definition),
      lacksEnergy: lacksEnergy,
    );
    final hasTrigger = definition.hasLifeTrigger;
    final width = this.width ?? (compact ? 92.0 : 114.0);
    final height = heightFor(width);
    // The words grow with the card, which grows with the size of text.
    final scale = width < 70
        ? (width / 70).clamp(0.85, 1.0)
        : (width / 92).clamp(1.0, 2.4);
    final cue = isAbout
        ? CardCue.about
        : selected
        ? CardCue.chosen
        : highlighted
        ? this.cue
        : null;

    final isCounter = cue == .counter;
    final sign = switch (cue?.sign) {
      final sign? => LookScope.of(context).signOf(sign),
      null => null,
    };
    final warns = isCounter && isUsedAtOnce && onTap != null;

    // Where a player is asked who blocks, the larger sign says it already.
    final showsShield = isBlocker && cue != .block;

    final glows = isWaiting || isAbout;
    final borderColor = isAbout
        ? colors.ember
        : selected
        ? colors.brand
        : isWaiting
        ? colors.ember
        : inBattle
        ? colors.danger
        : !highlighted
        ? colors.line
        : warns
        ? CounterMark.bright
        : (cue?.isAsked ?? false)
        ? colors.ember
        : colors.leaf;
    final borderWidth = (selected || glows || inBattle || highlighted)
        ? 3.0
        : 1.0;

    final frame = definition.changes == null
        ? null
        : CustomFrameShape(
            width: width,
            corner: 10,
            inset: borderWidth > 1 ? borderWidth : 0,
          );
    // The picture and what is written on it lie inside the frame together.
    final framePadding = EdgeInsets.all(frame?.padding ?? 0);
    final innerWidth = width - framePadding.horizontal;
    final pointerRing = isPointedAt
        ? _PointerRing(width: width, inset: borderWidth > 1 ? borderWidth : 0)
        : null;

    final semanticsParts = <String>[
      ...marks.semantics(words),
      if (rested) 'rested' else if (cannotAttack) 'cannot attack now',
      if (showsShield) 'can block',
      if (inBattle) 'in battle',
      if (isWaiting) 'waits for your answer',
      if (lacksEnergy)
        'not enough ${words.energy}'
      else if (dimmed)
        'not playable now',
      if (place != null) 'chosen as number $place',
      ?cue?.semantics,
      if (warns) 'a tap uses it at once',
      if (isIdea) 'idea of the coach',
    ];

    return Semantics(
      label: semanticsParts.join(', '),
      selected: selected ? true : null,
      child: CardTilt(
        rested: rested,
        child: SizedBox(
          width: width,
          height: height,
          child: CoachMark(
            isOn: isIdea,
            // The mark lies on the border.
            child: Stack(
              clipBehavior: .none,
              fit: .expand,
              children: [
                WaitingRing(
                  // The match waits for these, and they are all over the table.
                  isOn: glows || cue == .block || warns,
                  warning: warns
                      ? (instance?.instanceId ?? definition.id).hashCode
                      : null,
                  color: warns ? CounterMark.bright : null,
                  reach: width * 0.16,
                  shape: cue == .block
                      ? LookScope.of(context).blockShape
                      : .card,
                  corners: .circular(10),
                  child: CustomFrameLight(
                    shape: faded || dimmed ? null : frame,
                    seed: definition.id.hashCode,
                    isFrameFree: !isPointedAt,
                    glows: borderWidth == 1 && !isPointedAt,
                    child: CustomPaint(
                      painter: CardGroundPainter(
                        ground: colors.raised,
                        light: borderColor,
                        isBright: borderWidth > 1,
                        pointed: isPointedAt ? colors.ink : null,
                      ),
                      child: DecoratedBox(
                        position: .foreground,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: borderColor,
                            width: borderWidth,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: _pressable(
                            MediaQuery(
                              data: MediaQuery.of(context)
                                  .copyWith(textScaler: .linear(scale)),
                              child: Stack(
                                fit: .expand,
                                children: [
                                  Padding(
                                    padding: framePadding,
                                    child: CardArt(
                                      card: definition,
                                      builder: artBuilder,
                                      isGray: dimmed,
                                      fallback: DrawnCard(
                                        definition: definition,
                                        words: words,
                                        counter: inPlay || marks.showsCounter
                                            ? 0
                                            : counter,
                                        hasTrigger: !inPlay && hasTrigger,
                                        showsCost: !marks.showsCost,
                                        showsPower: !marks.showsPower,
                                        showsLife: !marks.showsLife,
                                      ),
                                    ),
                                  ),
                                  if (faded || rested || cannotAttack)
                                    ColoredBox(
                                      key: ValueKey(
                                        faded
                                            ? 'corsair_tile_faded'
                                            : rested
                                            ? 'corsair_tile_rested'
                                            : 'corsair_tile_cannot_attack',
                                      ),
                                      color: colors.ground.withValues(
                                        alpha: faded ? 0.5 : 0.25,
                                      ),
                                    ),
                                  if (dimmed) const _Dimmed(),
                                  // Below the numbers, which stay whole.
                                  if (frame == null) ?pointerRing,
                                  Padding(
                                    padding: framePadding,
                                    child: CardMarks._(
                                      marks,
                                      words: words,
                                      width: innerWidth,
                                      scale: scale,
                                      isReadable: CardMarks._isReadable(width),
                                      showsShield: showsShield,
                                      hasCounterMark: isCounter,
                                      hasRoundCounter:
                                          isCounter && sign != .edge,
                                    ),
                                  ),
                                  if (frame != null) ...[
                                    CustomFrameBase(
                                      key: const ValueKey(
                                        'corsair_custom_border',
                                      ),
                                      shape: frame,
                                      isDimmed: dimmed,
                                    ),
                                    ?pointerRing,
                                  ],
                                  if (sign != null && !isCounter)
                                    Align(
                                      alignment: const Alignment(0, 0.1),
                                      child: SignArt(
                                        key: const ValueKey('corsair_tile_cue'),
                                        style: sign,
                                        // Letters need more room than a drawing.
                                        size:
                                            width *
                                            (sign.sign == .energy
                                                ? 0.44
                                                : 0.34),
                                        place: place,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (sign != null && isCounter && sign != .edge)
                  // At the left, because the next card in the hand can cover
                  // the rest, and above the printed text.
                  Positioned(
                    left: width * 0.03,
                    top: height * 0.6 - width * 0.44,
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: SignArt(
                          key: const ValueKey('corsair_tile_counter_mark'),
                          style: sign,
                          size: width * 0.44,
                          counter: counter,
                        ),
                      ),
                    ),
                  ),
                if (sign == .edge)
                  Positioned(
                    left: -width * 0.008,
                    top: height * 0.19,
                    width: CounterMark.widthOn(width),
                    height: height * 0.41,
                    child: CounterMark(
                      key: const ValueKey('corsair_tile_counter_mark'),
                      word: words.counter,
                      counter: counter,
                      width: width,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a card lies on, and the light around it.
///
/// Not a `BoxShadow`: for a card that leans, a browser blurs that again in every
/// frame. See [Meshes].
@visibleForTesting
class const CardGroundPainter({
  required final Color ground,

  /// The color of the light, which [isBright] if something can be done.
  required final Color light,
  required final bool isBright,

  /// The color of more light while the mouse pointer is on the card.
  required final Color? pointed,
}) extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawShadowAround(
      card,
      light,
      blur: isBright ? 10 : 2,
      spread: isBright ? 1 : 0,
    );
    if (pointed case final color?) {
      canvas.drawShadowAround(card, color, blur: 16, spread: 3);
    }
    canvas.drawRRect(card, Paint()..color = ground);
  }

  @override
  bool shouldRepaint(CardGroundPainter old) =>
      old.ground != ground ||
      old.light != light ||
      old.isBright != isBright ||
      old.pointed != pointed;
}

/// Takes some of the light from what is below it. [CardArt] has made the picture
/// gray already. No card is faded or rested at the same time. In both themes it gets darker, because a lighter card would look
/// like a chosen one.
class const _Dimmed() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const ColoredBox(
    key: ValueKey('corsair_tile_dimmed'),
    color: Color(0x4D000000),
  );
}

/// Tells [builder] whether the mouse pointer is on what it builds.
class const _PointedAt({
  required final Widget Function(BuildContext context, bool isPointedAt)
  builder,
}) extends StatefulWidget {
  @override
  State<_PointedAt> createState() => _PointedAtState();
}

class _PointedAtState extends State<_PointedAt> {
  bool _isPointedAt = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _isPointedAt = true),
    onExit: (_) => setState(() => _isPointedAt = false),
    child: widget.builder(context, _isPointedAt),
  );
}

/// The ring in a card that the mouse pointer is on, in the color of a chosen
/// one, which has a sign, too. White would be lost on the white edge that many
/// cards have, and the line inside sets it off from a picture of its own color.
/// It leaves room for the border that says what can be done with the card.
class const _PointerRing({
  /// That of the card.
  required final double width,
  required final double inset,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final thickness = (width * 0.028).clamp(3.0, 6.0);
    final corner = 10 - inset;
    return Padding(
      key: const ValueKey('corsair_tile_pointer_ring'),
      padding: EdgeInsets.all(inset),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(corner),
          border: Border.all(color: colors.ground, width: thickness + 1.5),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(corner),
            border: Border.all(color: colors.brand, width: thickness),
          ),
        ),
      ),
    );
  }
}

/// The numbers and words of a card that its picture does not have.
class _Marks {
  _Marks({
    required this.definition,
    required int? cost,
    required int? power,
    required this.counter,
    required this.grantedKeywords,
    required this.inPlay,
    this.attachedEnergy = 0,
    this.isBare = false,
    this.lacksEnergy = false,
  }) : cost = cost ?? definition.cost,
       power = definition.type == .stage ? null : power ?? definition.power;

  final CardDefinition definition;
  final int? cost;
  final int? power;
  final int counter;
  final Set<CardKeyword> grantedKeywords;
  final int attachedEnergy;
  final bool inPlay;

  /// Whether the picture is only art, and says nothing about the card.
  final bool isBare;

  /// Whether there is too little Energy for [cost].
  final bool lacksEnergy;

  static bool _isBare(BuildContext context, CardDefinition card) {
    final number = CardPictures.numberOf(card);
    final pictures = CardPicturesScope.maybeOf(context);
    // The player's own picture is on top of the one that comes with the card.
    return pictures?.imageOf(number) == null
        ? card.changes?.isBare ?? false
        : pictures!.isMarked(number);
  }

  /// The card without its upgrades.
  late final CardDefinition printed = definition.changes?.before ?? definition;

  /// Another card that is on the picture, so that all numbers there are wrong.
  late final CardDefinition? pictured = isBare
      ? null
      : definition.changes?.pictured;

  late final bool costModified =
      cost != null && printed.cost != null && cost != printed.cost;
  late final bool powerModified =
      power != null && printed.power != null && power != printed.power;

  late final bool showsCost =
      definition.type != .leader &&
      cost != null &&
      (costModified || lacksEnergy || pictured != null || isBare);

  // In play, the number that counts is always in the same corner. A card in the
  // hand has only what differs from the printed one.
  late final bool showsPower =
      power != null && (inPlay || powerModified || pictured != null || isBare);

  late final bool showsCounter =
      !inPlay &&
      (counter != printed.counter ||
          _fights &&
              pictured != null &&
              counter > 0 &&
              counter != pictured!.counter ||
          isBare && counter > 0);

  /// Whether the picture has a counter that is not that of the card.
  late final bool coversCounter =
      (pictured?.counter ?? 0) > 0 && definition.counter != pictured!.counter;

  late final bool showsLife =
      definition.type == .leader &&
      (definition.life != printed.life || pictured != null || isBare);

  late final Set<CardKeyword> _now = {
    ...definition.keywords,
    ...grantedKeywords,
  };

  /// Keywords that the card has, and that are not on its picture.
  late final Set<CardKeyword> newKeywords = isBare
      ? _now
      : _now
            .difference((pictured ?? printed).keywords)
            // The text on the card says these, whatever its picture is.
            .difference(definition.ownKeywords.difference(definition.keywords));

  /// Whether [keyword] is nothing new, and only not on a bare picture.
  bool isOnlyNamed(CardKeyword keyword) =>
      isBare && printed.ownKeywords.contains(keyword);

  /// Keywords on the picture that the card does not have.
  late final Set<CardKeyword> lostKeywords = _fights
      ? pictured?.keywords.difference(_now) ?? const {}
      : const {};

  /// Whether the card is one that fights. Nobody expects the keywords or
  /// the trigger of a Character from an Event that has its picture, and what the
  /// picture says is covered.
  late final bool _fights =
      definition.type == .leader || definition.type == .character;

  /// Whether the picture has a trigger that the card does not have.
  late final bool lostTrigger =
      _fights &&
      (pictured?.hasLifeTrigger ?? false) &&
      !definition.hasLifeTrigger;

  /// What a screen reader says about the card.
  List<String> semantics(GameWords words) => [
    definition.nameWithId,
    words.cardType(definition.type).toLowerCase(),
    // As in the hexagon.
    if (pictured != null || isBare)
      definition.colors.map((color) => color.name).join(' and '),
    if (cost != null)
      if (costModified) 'cost $cost (base ${printed.cost})' else 'cost $cost',
    if (power != null)
      if (powerModified)
        'power $power (base ${printed.power})'
      else
        'power $power',
    if (attachedEnergy > 0) '+$attachedEnergy ${words.energy}',
    if (definition.type == .leader)
      '${words.life.toLowerCase()} ${definition.life ?? 0}',
    if (counter > 0) '${words.counter.toLowerCase()} $counter',
    if (definition.hasLifeTrigger) words.trigger.toLowerCase(),
    for (final keyword in _now.intersection(definition.ownKeywords))
      cardKeywordLabel(keyword, words),
    for (final keyword in grantedKeywords.difference(definition.ownKeywords))
      'granted ${cardKeywordLabel(keyword, words)}',
    if (definition.changes case final changes?) ...[
      if (changes.before == null) 'custom card' else 'upgraded',
      ...changes.names,
    ],
    for (final keyword in lostKeywords)
      'without ${cardKeywordLabel(keyword, words)}',
    if (lostTrigger) 'without ${words.trigger.toLowerCase()}',
  ];
}

/// What the picture of a card does not say, on top of it: changed numbers, new
/// keywords and abilities, and printed ones that are not true. The name of the
/// card is there, too, if the picture is that of another one.
class CardMarks extends StatelessWidget {
  const CardMarks._(
    this._marks, {
    required this.words,
    required this.width,
    required this.scale,
    required this.isReadable,
    this.showsShield = false,
    this.hasCounterMark = false,
    this.hasRoundCounter = false,
    this.explains = false,
  });

  final _Marks _marks;

  /// What the game calls its parts.
  final GameWords words;

  /// How wide the card is inside its frame.
  final double width;

  /// Whether there is room for what the card does.
  final bool isReadable;

  /// How much larger its words are than usual.
  final double scale;

  /// Whether it says what each upgrade does, where there is room. A card in play
  /// has only their names.
  final bool explains;

  /// Whether there is a shield, because the card can block now.
  final bool showsShield;

  /// Whether a sign at the left says the Counter already. All else is beside it.
  final bool hasCounterMark;

  /// Whether that sign is a round one, and not a [CounterMark].
  final bool hasRoundCounter;

  /// Whether a card that is [width] wide with its frame has room for what it
  /// does.
  static bool _isReadable(double width) => width >= 150;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final _Marks(
      :definition,
      :printed,
      :pictured,
      :cost,
      :power,
      :counter,
      :attachedEnergy,
    ) = _marks;
    Widget pill(
      String label, {
      Key? key,
      IconData? icon,
      bool isLost = false,
    }) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width * 0.8),
      child: _StatPill(
        key: key,
        icon: icon,
        label: label,
        background: isLost ? colors.dangerSoft : colors.emberSoft,
        foreground: isLost ? colors.onDangerSoft : colors.onEmberSoft,
        borderColor: isLost ? colors.danger : colors.ember,
        fontSize: 9.5,
        isStruck: isLost,
      ),
    );
    final names = definition.changes?.names ?? const <String>[];
    // The printed text begins at about 0.6 of it.
    final height = BoardCardTile.heightFor(width);
    final explained = [
      // The text that covers a wrong picture has them already.
      if (explains && isReadable && pictured == null && !_marks.isBare)
        for (final note in definition.upgradeNotes)
          if (names.contains(note.name)) note,
    ];
    // Right at the frame of a card that has one: above them, the printed numbers
    // that they cover would peek out.
    final inset = definition.changes == null
        ? DrawnCard.inset
        : CustomFrameShape.overlapFor(width);
    // Below the numbers in the corners, which stay where they cover printed ones.
    final pills = [
      if (_marks.showsCounter && !hasCounterMark)
        _StatPill(
          key: const ValueKey('corsair_tile_changed_counter_pill'),
          icon: RealmIcons.shieldCheck,
          label: _formatCounterPill(counter),
          background: colors.emberSoft,
          foreground: colors.onEmberSoft,
          borderColor: colors.ember,
        ),
      for (final keyword in _marks.newKeywords)
        pill(
          key: ValueKey('corsair_granted_keyword_${keyword.name}'),
          '${_marks.isOnlyNamed(keyword) ? '' : '+'}'
          '${cardKeywordLabel(keyword, words)}',
        ),
      if (explained.isEmpty)
        for (final name in names) pill(name, icon: RealmIcons.sparkle),
      for (final keyword in _marks.lostKeywords)
        pill(
          key: ValueKey('corsair_lost_keyword_${keyword.name}'),
          cardKeywordLabel(keyword, words),
          isLost: true,
        ),
      if (_marks.lostTrigger)
        pill(
          key: const ValueKey('corsair_lost_trigger'),
          words.trigger,
          isLost: true,
        ),
    ];
    // Nothing but a cover for a number that the card does not have.
    Widget cover(String name) =>
        ColoredBox(key: ValueKey('corsair_lost_$name'), color: colors.surface);
    return Stack(
      fit: .expand,
      children: [
        if (power == null && pictured?.power != null)
          Positioned(
            top: 0,
            right: 0,
            width: width * 0.5,
            height: width * 0.18,
            child: cover('power'),
          ),
        if (_marks.coversCounter)
          Positioned(
            top: BoardCardTile.heightFor(width) * 0.31,
            left: 0,
            width: width * 0.09,
            height: BoardCardTile.heightFor(width) * 0.3,
            child: cover('counter'),
          ),
        Positioned(
          top: inset,
          left: inset,
          right: inset,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: explained.isEmpty ? .infinity : height * 0.58,
            ),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              spacing: 3,
              children: [
                _Changes(
                  left: [
                    if (_marks.showsCost)
                      _StatPill.number(
                        context,
                        key: const ValueKey('corsair_tile_cost_pill'),
                        value: cost!,
                        printed: printed.cost,
                        isLowGood: true,
                        isRefused: _marks.lacksEnergy,
                        fontSize: 14,
                        covers: Size(width * 0.2, width * 0.16),
                      )
                    else if (_marks.showsLife)
                      _StatPill.number(
                        context,
                        key: const ValueKey('corsair_tile_changed_life_pill'),
                        icon: RealmIcons.heart,
                        value: definition.life!,
                        printed: printed.life,
                      )
                    else if (cost != null || definition.type == .leader)
                      // The printed number stays free.
                      SizedBox(height: math.max(width * 0.16, 20 * scale)),
                    if (explained.isEmpty && !hasCounterMark) ...pills,
                  ],
                  right: [
                    if (_marks.showsPower)
                      _StatPill.number(
                        context,
                        key: _marks.powerModified
                            ? const ValueKey('corsair_tile_power_pill')
                            : null,
                        value: power!,
                        printed: printed.power,
                        fontSize: 16,
                        // The printed number, which is longer on some other cards.
                        covers: pictured == null
                            ? Size(width * 0.38, width * 0.12)
                            : Size(width * 0.46, width * 0.15),
                      ),
                    if (attachedEnergy > 0)
                      _StatPill(
                        key: const ValueKey('corsair_tile_energy_pill'),
                        icon: RealmIcons.lightning,
                        label: '+$attachedEnergy',
                        background: colors.brand,
                        foreground: colors.onBrand,
                      ),
                  ],
                ),
                if (hasCounterMark && explained.isEmpty)
                  Padding(
                    padding: .only(
                      left: hasRoundCounter
                          ? width * 0.48
                          : CounterMark.widthOn(width),
                    ),
                    child: Align(
                      alignment: .topLeft,
                      child: FittedBox(
                        fit: .scaleDown,
                        child: Column(
                          crossAxisAlignment: .start,
                          spacing: 2,
                          children: pills,
                        ),
                      ),
                    ),
                  ),
                if (explained.isNotEmpty)
                  Flexible(
                    child: _Explained(pills: pills, notes: explained),
                  ),
              ],
            ),
          ),
        ),
        // Below the power and the Energy, where no other sign ever is, and above
        // where the text of a printed card begins.
        if (showsShield)
          Positioned(
            right: DrawnCard.inset,
            top: BoardCardTile.heightFor(width) * 0.44,
            child: _Shield(size: math.max(18, width * 0.24)),
          ),
        if (pictured != null || _marks.isBare)
          Align(
            alignment: .bottomCenter,
            child: _TrueText(
              definition: definition,
              words: words,
              isReadable: isReadable,
              width: width,
              overlap: CustomFrameShape.overlapFor(width),
              // Down from where the text of a printed card begins.
              height: pictured == null
                  ? 0
                  : BoardCardTile.heightFor(width) * 0.4,
            ),
          ),
      ],
    );
  }
}

/// The name, the colors, and the traits of a card, and what it does if
/// [isReadable], above those that are printed on the picture of another card.
class const _TrueText({
  required final CardDefinition definition,
  required final GameWords words,
  required final bool isReadable,

  /// How wide the card is.
  required final double width,

  /// How tall it is at least.
  required final double height,

  /// How much of its edge is below the frame.
  required final double overlap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = context.texts.tiny.copyWith(
      color: colors.ink,
      // Large, the words grow with the card.
      fontSize: isReadable ? 8.5 : 10,
      height: 1.15,
    );
    return Container(
      key: const ValueKey('corsair_tile_true_text'),
      color: colors.raised,
      constraints: BoxConstraints(minHeight: height),
      child: Padding(
        // The frame lies on its edge.
        padding:
            const EdgeInsets.fromLTRB(6, 3, 6, 5) +
            EdgeInsets.fromLTRB(overlap, 0, overlap, overlap),
        child: Column(
          mainAxisSize: .min,
          mainAxisAlignment: .spaceBetween,
          crossAxisAlignment: .stretch,
          spacing: 2,
          children: [
            Column(
              crossAxisAlignment: .stretch,
              spacing: 2,
              children: [
                Text(
                  definition.nameWithId,
                  maxLines: 2,
                  overflow: .ellipsis,
                  style: style.copyWith(fontWeight: .w700),
                ),
                if (isReadable && definition.effectText.isNotEmpty)
                  EffectText(
                    definition.effectText,
                    words: words,
                    maxLines: 8,
                    style: style.copyWith(
                      fontSize: 6,
                      height: 1.25,
                      fontWeight: .w400,
                    ),
                  ),
              ],
            ),
            // At the bottom, as on printed cards.
            Row(
              spacing: 4,
              children: [
                ColorWheel(
                  key: const ValueKey('corsair_tile_colors'),
                  colors: definition.colors,
                  size: math.max(14, width * 0.13),
                ),
                Expanded(
                  child: Text(
                    definition.traits.join(' / '),
                    key: const ValueKey('corsair_tile_traits'),
                    maxLines: 2,
                    overflow: .ellipsis,
                    style: style.copyWith(
                      fontSize: isReadable ? 6 : 7.5,
                      color: colors.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// What differs from the printed card: on the left its cost and what it was
/// granted, on the right its power and the Energy on it.
class const _Changes({
  required final List<Widget> left,
  required final List<Widget> right,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) => FittedBox(
      fit: .scaleDown,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: box.maxWidth),
        child: Row(
          mainAxisAlignment: .spaceBetween,
          crossAxisAlignment: .start,
          spacing: 2,
          children: [
            Column(crossAxisAlignment: .start, spacing: 2, children: left),
            Column(crossAxisAlignment: .end, spacing: 2, children: right),
          ],
        ),
      ),
    ),
  );
}

/// The [pills] of a card, and below them what its upgrades do, on a large picture.
/// All of it gets smaller where there is not enough height.
class const _Explained({
  required final List<Widget> pills,
  required final List<UpgradeNote> notes,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final style = context.texts.tiny.copyWith(
      color: colors.onEmberSoft,
      fontSize: 7,
      height: 1.2,
    );
    final name = style.copyWith(fontSize: 9.5, fontWeight: .w700, height: 1.1);
    return LayoutBuilder(
      builder: (context, box) => FittedBox(
        fit: .scaleDown,
        alignment: .topLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth),
          child: Column(
            crossAxisAlignment: .start,
            spacing: 3,
            children: [
              if (pills.isNotEmpty)
                Wrap(spacing: 3, runSpacing: 2, children: pills),
              for (final (name: title, :text) in notes)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.emberSoft,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: colors.ember),
                  ),
                  child: Padding(
                    padding: const .symmetric(horizontal: 5, vertical: 2),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Row(
                          mainAxisSize: .min,
                          spacing: 2,
                          children: [
                            Icon(
                              RealmIcons.sparkle,
                              size: MediaQuery.textScalerOf(context).scale(10),
                              color: colors.onEmberSoft,
                            ),
                            Flexible(child: Text(title, style: name)),
                          ],
                        ),
                        Text(text, style: style),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// On each Character that can block now.
class const _Shield({required final double size}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const key = ValueKey('corsair_tile_shield');
    final style = LookScope.of(context).signOf(.block);
    if (style != .shield) return SignArt(key: key, style: style, size: size);
    return Container(
      key: key,
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: .circle,
        color: colors.brand,
        border: Border.all(color: colors.surface, width: 2),
      ),
      child: Icon(RealmIcons.shield, size: size * 0.62, color: colors.onBrand),
    );
  }
}

/// A card that is only looked at: its picture, or a drawn one of that size, with
/// the same marks as on the table.
class const LargeCard({
  required final CardDefinition definition,
  required final GameWords words,
  required final double width,
  final CardArtBuilder? artBuilder,

  /// What it counts now, instead of what [definition] says.
  final int? cost,
  final int? power,
  final Set<CardKeyword> grantedKeywords = const {},
  super.key,
}) extends StatelessWidget {
  /// Whether [card] has a frame or marks, so that its picture is not enough.
  static bool saysMore(BuildContext context, CardDefinition card) =>
      card.changes != null || _Marks._isBare(context, card);

  @override
  Widget build(BuildContext context) {
    final marks = _Marks(
      definition: definition,
      cost: cost,
      power: power,
      counter: definition.counter,
      grantedKeywords: grantedKeywords,
      inPlay: false,
      isBare: _Marks._isBare(context, definition),
    );
    final scale = (width / 110).clamp(1.0, 2.6);
    final corner = math.max<double>(10, width * 0.05);
    final frame = definition.changes == null
        ? null
        : CustomFrameShape(width: width, corner: corner);
    final framePadding = EdgeInsets.all(frame?.padding ?? 0);
    return Semantics(
      label: marks.semantics(words).join(', '),
      child: ExcludeSemantics(
        child: CustomFrameLight(
          shape: frame,
          seed: definition.id.hashCode,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(corner),
            child: SizedBox(
              width: width,
              height: BoardCardTile.heightFor(width),
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: .linear(scale)),
                child: Stack(
                  fit: .expand,
                  children: [
                    Padding(
                      padding: framePadding,
                      child: CardArt(
                        card: definition,
                        builder: artBuilder,
                        fallback: DrawnCard(
                          definition: definition,
                          words: words,
                          counter: marks.showsCounter ? 0 : definition.counter,
                          hasTrigger: definition.hasLifeTrigger,
                          showsCost: !marks.showsCost,
                          showsPower: !marks.showsPower,
                          showsLife: !marks.showsLife,
                        ),
                      ),
                    ),
                    Padding(
                      padding: framePadding,
                      child: CardMarks._(
                        marks,
                        words: words,
                        width: width - framePadding.horizontal,
                        scale: scale,
                        isReadable: CardMarks._isReadable(width),
                        explains: true,
                      ),
                    ),
                    if (frame != null)
                      CustomFrameBase(
                        key: const ValueKey('corsair_custom_border'),
                        shape: frame,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Leans a rested card to the side, and makes it a little smaller, so that it
/// stays inside its place. Lying on its side, nobody could read it.
/// Leans [child] to the side while its card is rested. What lies on the card
/// leans with it.
class const CardTilt({
  required final bool rested,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return AnimatedRotation(
      turns: rested ? 7 / 360 : 0.0,
      duration: duration,
      curve: Curves.easeOutCubic,
      child: AnimatedScale(
        scale: rested ? 0.855 : 1,
        duration: duration,
        curve: Curves.easeOutCubic,
        child: child,
      ),
    );
  }
}

/// A whole card, drawn from what is known about it, for all that have no
/// picture. Its numbers are where a printed card has them.
class const DrawnCard({
  required final CardDefinition definition,
  required final GameWords words,
  required final int counter,
  required final bool hasTrigger,

  /// Whether its cost, power, and Life are on it, or on something above it.
  final bool showsCost = true,
  final bool showsPower = true,
  final bool showsLife = true,
  super.key,
}) extends StatelessWidget {
  /// How far its numbers are from its edges.
  static const inset = 5.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final texts = context.texts;
    final CardDefinition(:keywords, :cost, :power, :type) = definition;
    final below = [
      if (type == .event || type == .stage)
        Text(
          words.cardType(type).toUpperCase(),
          style: texts.tiny.copyWith(fontSize: 9, height: 1.1),
        ),
      if (counter > 0)
        _StatPill(
          key: const ValueKey('corsair_tile_counter_pill'),
          label: _formatCounterPill(counter),
          background: colors.emberSoft,
          foreground: colors.onEmberSoft,
        ),
      if (hasTrigger)
        _StatPill(
          key: const ValueKey('corsair_tile_trigger_pill'),
          label: triggerBadgeLabel(words),
          background: colors.brandSoft,
          foreground: colors.onBrandSoft,
        ),
    ];
    return ColoredBox(
      color: colors.raised,
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          _ColorStrip(
            colors: definition.colors,
            brightness: RealmStyle.of(context).brightness,
          ),
          Expanded(
            child: Stack(
              fit: .expand,
              children: [
                CardFallbackArt(card: definition),
                Positioned(
                  top: 0,
                  left: inset,
                  right: inset,
                  child: _Changes(
                    left: [
                      if (type == .leader && showsLife)
                        _StatPill(
                          key: const ValueKey('corsair_tile_life_pill'),
                          label:
                              '${words.life.characters.first}'
                              '${definition.life ?? 0}',
                          background: colors.leafSoft,
                          foreground: colors.onLeafSoft,
                        )
                      else if (cost != null && showsCost && type != .leader)
                        _StatPill(
                          key: const ValueKey('corsair_tile_cost_pill'),
                          label: '$cost',
                          background: colors.sunken,
                          foreground: colors.ink,
                        ),
                    ],
                    right: [
                      if (power != null && type != .stage && showsPower)
                        _StatPill(
                          label: '$power',
                          background: colors.surface,
                          foreground: colors.ink,
                          fontSize: 14,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 3, 4, 3),
            child: Column(
              crossAxisAlignment: .start,
              spacing: 2,
              children: [
                _Name(
                  definition.name,
                  maxLines: keywords.isEmpty || below.isEmpty ? 2 : 1,
                  style: texts.tiny.copyWith(
                    color: colors.ink,
                    fontWeight: .w600,
                    fontSize: 11,
                    height: 1.1,
                  ),
                ),
                if (keywords.isNotEmpty)
                  Text(
                    keywords.map((k) => cardKeywordLabel(k, words)).join(' · '),
                    maxLines: 1,
                    overflow: .ellipsis,
                    style: texts.tiny.copyWith(
                      color: colors.brand,
                      fontWeight: .w600,
                      fontSize: 9.5,
                      height: 1.1,
                    ),
                  ),
                if (below.isNotEmpty)
                  FittedBox(
                    fit: .scaleDown,
                    alignment: .centerLeft,
                    child: Row(spacing: 3, children: below),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A name, which gets smaller where it would break inside of a word.
class const _Name(
  final String name, {
  required final int maxLines,
  required final TextStyle style,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => name.contains(' ')
      ? Text(name, maxLines: maxLines, overflow: .ellipsis, style: style)
      : FittedBox(
          fit: .scaleDown,
          child: Text(name, maxLines: 1, style: style),
        );
}

/// Decorative face-down card back tile for hidden hands and face-down Life.
class CardBackTile extends StatelessWidget {
  /// Creates a [CardBackTile].
  const CardBackTile({
    this.width = 24,
    this.height = 34,
    this.label,
    this.isMine = true,
    super.key,
  });

  /// Whether the card belongs to the side at the bottom of the table. Each side
  /// has its own sleeves.
  final bool isMine;

  /// Tile width.
  final double width;

  /// Tile height.
  final double height;

  /// Optional centered short label (e.g. count or icon text).
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (back, onBack) = context.isInk
        ? (colors.brandSoft, colors.onBrandSoft)
        : (colors.leafSoft, colors.onLeafSoft);
    final design = LookScope.of(context).side(isMine: isMine).sleeve;
    final corners = BorderRadius.circular(5);
    Widget sign(String text, {bool isOnDesign = false}) => Center(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: isOnDesign ? 2 : 0),
        decoration: BoxDecoration(
          color: back,
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(
          text,
          style: context.texts.tiny.copyWith(
            color: onBack,
            fontWeight: .w700,
            fontSize: 10,
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: Container(
        width: width,
        height: height,
        clipBehavior: design == null ? .none : .antiAlias,
        decoration: BoxDecoration(color: back, borderRadius: corners),
        foregroundDecoration: BoxDecoration(
          borderRadius: corners,
          border: Border.all(color: colors.lineStrong),
        ),
        child: design == null
            ? sign(label ?? '◆')
            : Stack(
                fit: .expand,
                children: [
                  DesignPaint(
                    design: design,
                    kind: .sleeve,
                    fallback: sign('◆'),
                  ),
                  if (label case final label?) sign(label, isOnDesign: true),
                ],
              ),
      ),
    );
  }
}

class _ColorStrip extends StatelessWidget {
  const _ColorStrip({required this.colors, required this.brightness});

  final Set<CardColor> colors;
  final Brightness brightness;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 5,
    child: Row(
      // Without this, the boxes have no height, and nobody sees them.
      crossAxisAlignment: .stretch,
      children: [
        for (final color in colors)
          Expanded(
            child: ColoredBox(color: cardColorAccent(color, brightness)),
          ),
      ],
    ),
  );
}

String _formatCounterPill(int counter) =>
    counter > 0 && counter % 1000 == 0 ? '+${counter ~/ 1000}k' : '+$counter';

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.label,
    required this.background,
    required this.foreground,
    this.prefix,
    this.icon,
    this.borderColor,
    this.fontSize = 11,
    this.isStruck = false,
    this.covers = .zero,
    super.key,
  });

  /// The number [value], with an arrow and a color if it is not the [printed]
  /// one. One that [isRefused] has a red number, whatever is printed.
  factory _StatPill.number(
    BuildContext context, {
    required int value,
    required int? printed,
    bool isLowGood = false,
    bool isRefused = false,
    IconData? icon,
    double fontSize = 11,
    Size covers = .zero,
    Key? key,
  }) {
    final colors = context.colors;
    final isUp = value > (printed ?? value);
    final isChanged = value != (printed ?? value);
    final (background, foreground, border) = isRefused
        ? (_refused, _onRefused, null)
        : !isChanged
        ? (colors.surface, colors.ink, null)
        : isUp != isLowGood
        ? (colors.leafSoft, colors.onLeafSoft, colors.leaf)
        : (colors.dangerSoft, colors.onDangerSoft, colors.danger);
    return _StatPill(
      key: key,
      icon: icon,
      prefix: !isChanged
          ? null
          : isUp
          ? '↑'
          : '↓',
      label: '$value',
      background: background,
      foreground: foreground,
      borderColor: border,
      fontSize: fontSize,
      covers: covers,
    );
  }

  // A quiet hint on a dark card, the same in both themes: only the number is red.
  static const _refused = Color(0xFF2B2224);
  static const _onRefused = Color(0xFFFF9D94);

  final String? prefix;
  final IconData? icon;
  final String label;
  final Color background;
  final Color foreground;
  final Color? borderColor;
  final double fontSize;

  /// Whether it is not true, although it is printed.
  final bool isStruck;

  /// How large it is at least, to hide the printed number.
  final Size covers;

  @override
  Widget build(BuildContext context) {
    final style = context.texts.tiny.copyWith(
      color: foreground,
      fontWeight: .w700,
      fontSize: fontSize,
      height: 1.1,
      decoration: isStruck ? .lineThrough : null,
      decorationThickness: 2,
    );
    final labelText = Text(
      label,
      maxLines: 1,
      overflow: .ellipsis,
      style: style,
    );
    final content = prefix == null && icon == null
        ? labelText
        : Row(
            mainAxisSize: .min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: MediaQuery.textScalerOf(context).scale(10),
                  color: foreground,
                ),
                const SizedBox(width: 2),
              ],
              if (prefix != null) Text(prefix!, style: style),
              Flexible(child: labelText),
            ],
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
        border: borderColor == null ? null : Border.all(color: borderColor!),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        child: covers == .zero
            ? content
            : ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: covers.width - 8,
                  minHeight: covers.height - 2,
                ),
                child: Center(widthFactor: 1, heightFactor: 1, child: content),
              ),
      ),
    );
  }
}
