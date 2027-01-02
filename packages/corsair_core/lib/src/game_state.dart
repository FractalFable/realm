import 'dart:convert';
import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_catalog.dart'
    show CardAttribute, CardCatalog, CardDefinition, CardKeyword, CardType;

part 'game_state/log_entry.dart';
part 'game_state/prompts.dart';

/// A copy of [list] that nobody can change, or [known] if there is no [list].
/// States share such lists, since most actions leave most of them as they are.
List<T> _frozenOr<T>(List<T>? list, List<T> known) =>
    list == null ? known : List<T>.unmodifiable(list);

/// [spots] of the Characters [before], brought up to date for those [after].
/// Whoever stays keeps its spot. A new one gets the spot [chosen], if it is
/// free, or the first free one.
List<int> _spotsAfter(
  List<CardInstance> before,
  List<int> spots,
  List<CardInstance> after, {
  int? chosen,
}) {
  var isSame = before.length == after.length;
  for (var i = 0; isSame && i < after.length; i++) {
    isSame = before[i].instanceId == after[i].instanceId;
  }
  if (isSame) return spots;
  final result = List.filled(after.length, -1);
  for (var i = 0; i < after.length; i++) {
    final id = after[i].instanceId;
    final was = before.indexWhere((card) => card.instanceId == id);
    if (was >= 0) result[i] = spots[was];
  }
  for (var i = 0; i < after.length; i++) {
    if (result[i] >= 0) continue;
    var spot = chosen ?? 0;
    if (result.contains(spot)) spot = 0;
    while (result.contains(spot)) {
      spot++;
    }
    result[i] = spot;
  }
  return List.unmodifiable(result);
}

/// [spots] if they give each of [count] Characters one of its own, or else the
/// first ones in a row.
List<int> spotsOrFirst(int count, List<int>? spots) => List.unmodifiable(
  spots != null &&
          spots.length == count &&
          spots.toSet().length == count &&
          spots.every((spot) => spot >= 0)
      ? spots
      : [for (var i = 0; i < count; i++) i],
);

/// Player seat in a 1v1 match.
enum PlayerSeat {
  p1,
  p2;

  /// The opposing seat.
  PlayerSeat get opponent => this == .p1 ? .p2 : .p1;

  /// Parses a [PlayerSeat] from its wire [name].
  static PlayerSeat fromName(String name) => switch (name) {
    'p1' => .p1,
    'p2' => .p2,
    _ => throw ArgumentError.value(name, 'seat', 'Unknown PlayerSeat.'),
  };
}

/// Official turn and match lifecycle phases.
enum TurnPhase {
  chooseTurnOrder,
  mulligan,
  refresh,
  draw,
  energy,
  main,
  end,
  gameOver;

  /// Parses a [TurnPhase] from its wire [name].
  static TurnPhase fromName(String name) {
    if (name == 'don') {
      return .energy;
    }
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'phase', 'Unknown TurnPhase.');
  }
}

/// Sub-steps within a declared battle during the Main Phase.
enum BattleStep {
  attack,
  block,
  counter,
  damage;

  /// Parses a [BattleStep] from its wire [name].
  static BattleStep fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'step', 'Unknown BattleStep.');
  }
}

/// Reason a match terminated.
enum EndReason {
  zeroLifeDamage,
  deckOut,
  concede,
  disconnectForfeit,

  /// A card says that its player wins.
  effect,

  /// The loser took too long in an online match.
  timeLimit,

  /// The time for a game of a tournament was over, and the winner was ahead.
  roundTime;

  /// Parses an [EndReason] from its wire [name].
  static EndReason fromName(String name) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    throw ArgumentError.value(name, 'reason', 'Unknown EndReason.');
  }
}

/// How far a turn or an attack has got in its graph of phases.
@immutable
class const PhasePoint(
  /// The phase, by its ID in the rules.
  final String id, {

  /// How many of its automatic steps have run.
  final int stepsDone = 0,
});

/// Concrete physical card instance tracked uniquely within a match.
@immutable
// The only fields that change keep what was looked up, which nobody can see.
// ignore: must_be_immutable
class CardInstance {
  /// Creates a [CardInstance].
  CardInstance({
    required this.instanceId,
    required this.cardId,
    this.rested = false,
    this.attachedEnergy = 0,
    this.turnPlayed = 0,
    this.faceUp = false,
    Set<String> usedOncePerTurnAbilityIds = const {},
  }) : usedOncePerTurnAbilityIds = usedOncePerTurnAbilityIds.isEmpty
           ? const {}
           : Set.unmodifiable(usedOncePerTurnAbilityIds);

  /// Takes the set as it is, because nobody can change it.
  CardInstance._shared({
    required this.instanceId,
    required this.cardId,
    required this.rested,
    required this.attachedEnergy,
    required this.turnPlayed,
    required this.faceUp,
    required this.usedOncePerTurnAbilityIds,
    required this._catalog,
    required this._definition,
  });

  /// Decodes a [CardInstance] from JSON.
  factory CardInstance.fromJson(Map<String, Object?> json) => CardInstance(
    instanceId: json['instanceId']! as String,
    cardId: json['cardId']! as String,
    rested: (json['rested'] as bool?) ?? false,
    attachedEnergy:
        ((json['attachedEnergy'] ?? json['attachedDon']) as int?) ?? 0,
    turnPlayed: (json['turnPlayed'] as int?) ?? 0,
    faceUp: (json['faceUp'] as bool?) ?? false,
    usedOncePerTurnAbilityIds: {
      for (final id
          in (json['usedOncePerTurnAbilityIds'] as List<Object?>?) ?? const [])
        id! as String,
    },
  );

  /// Unique per-match card instance identifier (e.g. `p1_0`).
  final String instanceId;

  /// Printing ID referencing [CardCatalog].
  final String cardId;

  /// Whether this card is currently rested (tapped).
  final bool rested;

  /// Number of Energy cards currently attached to this card.
  final int attachedEnergy;

  /// Match turn number on which this card entered play (0 for Leader).
  final int turnPlayed;

  /// Whether a Life card is currently face-up.
  final bool faceUp;

  /// Ability IDs already used this turn: those marked `[Once Per Turn]`, and
  /// those of `[Activate: Main]` that cost nothing.
  final Set<String> usedOncePerTurnAbilityIds;

  /// Returns an updated copy of this instance.
  CardInstance copyWith({
    bool? rested,
    int? attachedEnergy,
    int? turnPlayed,
    bool? faceUp,
    Set<String>? usedOncePerTurnAbilityIds,
  }) => CardInstance._shared(
    instanceId: instanceId,
    cardId: cardId,
    rested: rested ?? this.rested,
    attachedEnergy: attachedEnergy ?? this.attachedEnergy,
    turnPlayed: turnPlayed ?? this.turnPlayed,
    faceUp: faceUp ?? this.faceUp,
    usedOncePerTurnAbilityIds: usedOncePerTurnAbilityIds == null
        ? this.usedOncePerTurnAbilityIds
        : usedOncePerTurnAbilityIds.isEmpty
        ? const {}
        : Set.unmodifiable(usedOncePerTurnAbilityIds),
    catalog: _catalog,
    definition: _definition,
  );

  /// What [catalog] says about this card. It is only looked up once, because a
  /// bot asks for it millions of times.
  @internal
  CardDefinition definitionIn(CardCatalog catalog) {
    if (_definition case final known? when identical(_catalog, catalog)) {
      return known;
    }
    final found = catalog.require(cardId);
    _catalog = catalog;
    return _definition = found;
  }

  CardCatalog? _catalog;
  CardDefinition? _definition;

  /// Encodes this instance to JSON.
  Map<String, Object?> toJson() => {
    'instanceId': instanceId,
    'cardId': cardId,
    if (rested) 'rested': true,
    if (attachedEnergy > 0) 'attachedEnergy': attachedEnergy,
    if (turnPlayed > 0) 'turnPlayed': turnPlayed,
    if (faceUp) 'faceUp': true,
    if (usedOncePerTurnAbilityIds.isNotEmpty)
      'usedOncePerTurnAbilityIds': usedOncePerTurnAbilityIds.toList(),
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CardInstance &&
          other.instanceId == instanceId &&
          other.cardId == cardId &&
          other.rested == rested &&
          other.attachedEnergy == attachedEnergy &&
          other.turnPlayed == turnPlayed &&
          other.faceUp == faceUp &&
          other.usedOncePerTurnAbilityIds.length ==
              usedOncePerTurnAbilityIds.length &&
          other.usedOncePerTurnAbilityIds.containsAll(
            usedOncePerTurnAbilityIds,
          ));

  @override
  int get hashCode => Object.hash(
    instanceId,
    cardId,
    rested,
    attachedEnergy,
    turnPlayed,
    faceUp,
    Object.hashAllUnordered(usedOncePerTurnAbilityIds),
  );
}

/// Temporary power or cost delta applied to a single card instance.
@immutable
class const StatModifier({
  required final String targetInstanceId,
  required final int delta,
  required final ModifierDuration duration,
  required final PlayerSeat sourceSeat,

  /// Whether [delta] takes the place of the printed number.
  final bool isBase = false,
}) {
  /// Decodes a [StatModifier] from JSON.
  factory StatModifier.fromJson(Map<String, Object?> json) => StatModifier(
    targetInstanceId: json['targetInstanceId']! as String,
    delta: json['delta']! as int,
    duration: ModifierDuration.fromName(json['duration']! as String),
    sourceSeat: PlayerSeat.fromName(json['sourceSeat']! as String),
    isBase: json['isBase'] as bool? ?? false,
  );

  /// This modifier with another [duration].
  StatModifier lasting(ModifierDuration duration) => StatModifier(
    targetInstanceId: targetInstanceId,
    delta: delta,
    duration: duration,
    sourceSeat: sourceSeat,
    isBase: isBase,
  );

  /// Encodes this modifier to JSON.
  Map<String, Object?> toJson() => {
    'targetInstanceId': targetInstanceId,
    'delta': delta,
    'duration': duration.name,
    'sourceSeat': sourceSeat.name,
    if (isBase) 'isBase': true,
  };
}

/// Something that a player may not do for a while.
@immutable
class const Restriction({
  required final Forbidden what,

  required final ModifierDuration duration,
  required final PlayerSeat sourceSeat,

  /// Whose cards, and which. The owner is as [sourceSeat] sees it. `null` if
  /// [what] is about the effects of [sourceSeat].
  final TargetFilter? filter,

  /// Only effects of cards of these types, if there are any.
  final Set<CardType> cardTypes = const {},

  /// Whether cards from other places than the hand can still be played.
  final bool fromHand = false,
}) {
  /// Decodes a [Restriction] from JSON.
  factory Restriction.fromJson(Map<String, Object?> json) => Restriction(
    what: Forbidden.values.byName(json['what']! as String),
    filter: switch (json['filter']) {
      final Map<Object?, Object?> filter => TargetFilter.fromJson(
        filter.cast<String, Object?>(),
      ),
      _ => null,
    },
    cardTypes: {
      for (final raw in (json['cardTypes'] as List<Object?>?) ?? const [])
        CardType.fromName(raw! as String),
    },
    duration: ModifierDuration.fromName(json['duration']! as String),
    sourceSeat: PlayerSeat.fromName(json['sourceSeat']! as String),
    fromHand: json['fromHand'] as bool? ?? false,
  );

  /// This restriction with another [duration].
  Restriction lasting(ModifierDuration duration) => Restriction(
    what: what,
    filter: filter,
    cardTypes: cardTypes,
    duration: duration,
    sourceSeat: sourceSeat,
    fromHand: fromHand,
  );

  /// Encodes this to JSON.
  Map<String, Object?> toJson() => {
    'what': what.name,
    'filter': ?filter?.toJson(),
    if (cardTypes.isNotEmpty) 'cardTypes': [for (final t in cardTypes) t.name],
    'duration': duration.name,
    'sourceSeat': sourceSeat.name,
    if (fromHand) 'fromHand': true,
  };
}

/// Temporary [CardKeyword] granted to a single card instance.
@immutable
class const KeywordModifier({
  required final String targetInstanceId,
  required final CardKeyword keyword,
  required final ModifierDuration duration,
  required final PlayerSeat sourceSeat,

  /// Against which cards it helps, if not against all.
  final TargetFilter? against,

  /// The attribute that [CardKeyword.moreAttributes] adds.
  final CardAttribute? attribute,

  /// How much, for a keyword that is [CardKeyword.isCounted].
  final int? count,

  /// What [CardKeyword.givenAbility] gives, and the ID of the card that did.
  final CardAbility? ability,
  final String? abilityCardId,
}) {
  /// Decodes a [KeywordModifier] from JSON.
  factory KeywordModifier.fromJson(Map<String, Object?> json) =>
      KeywordModifier(
        targetInstanceId: json['targetInstanceId']! as String,
        keyword: CardKeyword.fromName(json['keyword']! as String),
        duration: ModifierDuration.fromName(json['duration']! as String),
        sourceSeat: PlayerSeat.fromName(json['sourceSeat']! as String),
        against: switch (json['against']) {
          final Map<Object?, Object?> filter => TargetFilter.fromJson(
            filter.cast<String, Object?>(),
          ),
          _ => null,
        },
        attribute: switch (json['attribute']) {
          final String attribute => CardAttribute.fromName(attribute),
          _ => null,
        },
        count: json['count'] as int?,
        ability: switch (json['ability']) {
          final Map<Object?, Object?> ability => CardAbility.fromJson(
            ability.cast<String, Object?>(),
          ),
          _ => null,
        },
        abilityCardId: json['abilityCardId'] as String?,
      );

  /// This modifier with another [duration].
  KeywordModifier lasting(ModifierDuration duration) => KeywordModifier(
    targetInstanceId: targetInstanceId,
    keyword: keyword,
    duration: duration,
    sourceSeat: sourceSeat,
    against: against,
    attribute: attribute,
    count: count,
    ability: ability,
    abilityCardId: abilityCardId,
  );

  /// Encodes this modifier to JSON.
  Map<String, Object?> toJson() => {
    'targetInstanceId': targetInstanceId,
    'keyword': keyword.name,
    'duration': duration.name,
    'sourceSeat': sourceSeat.name,
    if (against != null) 'against': against!.toJson(),
    'attribute': ?attribute?.name,
    'count': ?count,
    'ability': ?ability?.toJson(),
    'abilityCardId': ?abilityCardId,
  };
}

/// Active combat state during the Main Phase.
@immutable
class const ActiveBattle({
  required final PlayerSeat attackerSeat,
  required final String attackerInstanceId,
  required final PlayerSeat defenderSeat,
  required final String targetInstanceId,
  required final BattleStep step,
  final int counterPowerBonus = 0,
  final bool blockerUsed = false,
  final int remainingLeaderDamage = 0,

  /// Where this attack is, or `null` for the phase that fits [step].
  final PhasePoint? point,

  /// The targets for which [AbilityTrigger.onBattle] has happened. No card
  /// comes twice, so that two cannot turn an attack to each other forever.
  final Set<String> metTargets = const {},

  /// The match right before the damage, if an ability reacts to the end of a
  /// battle. The cards may be gone by then.
  final GameState? beforeDamage,

  /// Whether only those abilities are left.
  final bool isOver = false,

  /// What abilities have put off until the end of this battle.
  final List<PendingTrigger> atEnd = const [],
}) {
  /// Decodes an [ActiveBattle] from JSON.
  factory ActiveBattle.fromJson(Map<String, Object?> json) => ActiveBattle(
    attackerSeat: PlayerSeat.fromName(json['attackerSeat']! as String),
    attackerInstanceId: json['attackerInstanceId']! as String,
    defenderSeat: PlayerSeat.fromName(json['defenderSeat']! as String),
    targetInstanceId: json['targetInstanceId']! as String,
    step: BattleStep.fromName(json['step']! as String),
    counterPowerBonus: (json['counterPowerBonus'] as int?) ?? 0,
    blockerUsed: (json['blockerUsed'] as bool?) ?? false,
    remainingLeaderDamage: (json['remainingLeaderDamage'] as int?) ?? 0,
  );

  /// This battle without what players must not see.
  ActiveBattle get projected => ActiveBattle(
    attackerSeat: attackerSeat,
    attackerInstanceId: attackerInstanceId,
    defenderSeat: defenderSeat,
    targetInstanceId: targetInstanceId,
    step: step,
    counterPowerBonus: counterPowerBonus,
    blockerUsed: blockerUsed,
    remainingLeaderDamage: remainingLeaderDamage,
    point: point,
  );

  /// The card that battles [instanceId], if that is in this battle.
  String? opposite(String instanceId) => instanceId == attackerInstanceId
      ? targetInstanceId
      : instanceId == targetInstanceId
      ? attackerInstanceId
      : null;

  /// Returns an updated copy of this battle.
  ActiveBattle copyWith({
    String? targetInstanceId,
    BattleStep? step,
    int? counterPowerBonus,
    bool? blockerUsed,
    int? remainingLeaderDamage,
    PhasePoint? point,
    Set<String>? metTargets,
    GameState? beforeDamage,
    bool? isOver,
    List<PendingTrigger>? atEnd,
  }) => ActiveBattle(
    attackerSeat: attackerSeat,
    attackerInstanceId: attackerInstanceId,
    defenderSeat: defenderSeat,
    targetInstanceId: targetInstanceId ?? this.targetInstanceId,
    step: step ?? this.step,
    counterPowerBonus: counterPowerBonus ?? this.counterPowerBonus,
    blockerUsed: blockerUsed ?? this.blockerUsed,
    remainingLeaderDamage: remainingLeaderDamage ?? this.remainingLeaderDamage,
    point: point ?? this.point,
    metTargets: metTargets ?? this.metTargets,
    beforeDamage: beforeDamage ?? this.beforeDamage,
    isOver: isOver ?? this.isOver,
    atEnd: atEnd ?? this.atEnd,
  );

  /// Encodes this battle to JSON.
  Map<String, Object?> toJson() => {
    'attackerSeat': attackerSeat.name,
    'attackerInstanceId': attackerInstanceId,
    'defenderSeat': defenderSeat.name,
    'targetInstanceId': targetInstanceId,
    'step': step.name,
    if (counterPowerBonus != 0) 'counterPowerBonus': counterPowerBonus,
    if (blockerUsed) 'blockerUsed': true,
    if (remainingLeaderDamage > 0)
      'remainingLeaderDamage': remainingLeaderDamage,
  };
}

/// What a player's board shows to somebody who may not see all of it.
abstract interface class BoardView {
  PlayerSeat get seat;
  CardInstance get leader;
  List<CardInstance> get characters;

  /// On which spot each of the [characters] lies, from the left, starting at 0.
  /// Only for the eye: no rule, effect, or bot goes by it.
  List<int> get characterSpots;
  CardInstance? get stage;
  int get activeEnergy;
  int get restedEnergy;
  List<CardInstance> get trash;
  int get handCount;
  int get deckCount;
  int get lifeCount;

  /// Which Life cards both players see, from the top.
  List<bool> get lifeFaceUp;

  /// The cards in hand, or none if they are hidden.
  List<CardInstance> get knownHand;
}

/// Finds Characters by where they lie.
extension CharacterSpots on BoardView {
  /// The Character on [spot], if there is one.
  CardInstance? characterOn(int spot) {
    final index = characterSpots.indexOf(spot);
    return index < 0 ? null : characters[index];
  }

  /// Where a Character goes for which nobody chooses a spot.
  int get firstFreeSpot {
    var spot = 0;
    while (characterSpots.contains(spot)) {
      spot++;
    }
    return spot;
  }
}

/// Something of this turn that a card can ask for later. See [TurnEvent].
typedef TurnMemory = ({
  TurnEvent what,

  /// Whose card it is about.
  PlayerSeat seat,

  /// That card, and the cost printed on it.
  String cardId,
  int cost,
});

/// [memory] as JSON. [turnMemoryFromJson] reads it.
Map<String, Object?> turnMemoryToJson(TurnMemory memory) => {
  'what': memory.what.name,
  'seat': memory.seat.name,
  'cardId': memory.cardId,
  'cost': memory.cost,
};

TurnMemory turnMemoryFromJson(Map<String, Object?> json) => (
  what: TurnEvent.fromName(json['what']! as String),
  seat: PlayerSeat.fromName(json['seat']! as String),
  cardId: json['cardId']! as String,
  cost: json['cost']! as int,
);

/// What the rules in `match_rules.dart` need to know about a match. Both the
/// whole state and what one player sees of it have this.
abstract interface class MatchView {
  int get turnNumber;
  PlayerSeat get activePlayer;
  ActiveBattle? get battle;
  List<StatModifier> get powerModifiers;
  List<StatModifier> get costModifiers;
  List<KeywordModifier> get keywordModifiers;
  List<Restriction> get restrictions;

  /// The players of whose hands an effect trashed cards in this turn. Only kept
  /// if a card asks for it.
  Set<PlayerSeat> get handsTrashed;

  /// What has happened in this turn, of what a card asks for.
  Set<TurnMemory> get remembered;
  BoardView boardOf(PlayerSeat seat);
}

/// All zones owned by one player.
@immutable
class PlayerBoardState implements BoardView {
  /// Creates a [PlayerBoardState].
  PlayerBoardState({
    required this.seat,
    required this.leader,
    required List<CardInstance> characters,
    required this.activeEnergy,
    required this.restedEnergy,
    required this.energyDeck,
    required List<CardInstance> deck,
    required List<CardInstance> hand,
    required List<CardInstance> life,
    required List<CardInstance> trash,
    this.stage,
    List<int>? characterSpots,
    this.shownInHand = const [],
  }) : characters = List.unmodifiable(characters),
       characterSpots = spotsOrFirst(characters.length, characterSpots),
       deck = List.unmodifiable(deck),
       hand = List.unmodifiable(hand),
       life = List.unmodifiable(life),
       trash = List.unmodifiable(trash);

  /// Takes the lists as they are, because nobody can change them.
  PlayerBoardState._shared({
    required this.seat,
    required this.leader,
    required this.characters,
    required this.characterSpots,
    required this.stage,
    required this.activeEnergy,
    required this.restedEnergy,
    required this.energyDeck,
    required this.deck,
    required this.hand,
    required this.shownInHand,
    required this.life,
    required this.trash,
  });

  /// Seat that owns this board.
  @override
  final PlayerSeat seat;

  /// The player's Leader card (always in play).
  @override
  final CardInstance leader;

  /// Up to `GameRules.maxCharacters` Characters currently on the board.
  @override
  final List<CardInstance> characters;

  @override
  final List<int> characterSpots;

  /// Optional Stage card currently in play (max 1).
  @override
  final CardInstance? stage;

  /// Active (untapped) Energy cards in the Cost Area.
  @override
  final int activeEnergy;

  /// Rested (tapped) Energy cards in the Cost Area.
  @override
  final int restedEnergy;

  /// Remaining Energy cards in the Energy Deck.
  final int energyDeck;

  /// Main Deck ordered from top (index 0) to bottom (last index).
  final List<CardInstance> deck;

  /// Cards currently in the player's hand.
  final List<CardInstance> hand;

  /// The card IDs in [hand] that both players know of, because everybody saw
  /// them get there or their owner has shown them.
  ///
  /// IDs and not instances: when one of two copies goes, nobody can tell
  /// whether it was the one that they saw.
  final List<String> shownInHand;

  /// Life Area ordered from top (index 0, next taken) to bottom.
  final List<CardInstance> life;

  /// Public Trash pile ordered from oldest (index 0) to newest (last).
  @override
  final List<CardInstance> trash;

  @override
  int get handCount => hand.length;

  @override
  int get deckCount => deck.length;

  @override
  int get lifeCount => life.length;

  @override
  List<bool> get lifeFaceUp => [for (final card in life) card.faceUp];

  @override
  List<CardInstance> get knownHand => hand;

  /// The Leader, Characters, and Stage, in that order.
  ///
  /// Nobody may change this list, though it lets them.
  late final List<CardInstance> inPlay = _inPlay();

  List<CardInstance> _inPlay() {
    final count = characters.length;
    final stage = this.stage;
    final cards = List.filled(count + (stage == null ? 1 : 2), leader);
    for (var i = 0; i < count; i++) {
      cards[i + 1] = characters[i];
    }
    if (stage != null) {
      cards[count + 1] = stage;
    }
    return cards;
  }

  /// Total Energy currently controlled across all zones (should always be 10).
  late final int totalEnergy =
      energyDeck +
      activeEnergy +
      restedEnergy +
      leader.attachedEnergy +
      characters.fold<int>(0, (sum, c) => sum + c.attachedEnergy);

  /// This board with the Character [instanceId] on [spot]. One that lies there
  /// takes its spot instead.
  PlayerBoardState moved(String instanceId, int spot) {
    final index = characters.indexWhere((c) => c.instanceId == instanceId);
    if (index < 0) return this;
    final before = characterSpots[index];
    return copyWith(
      characterSpots: List.unmodifiable([
        for (final other in characterSpots)
          if (other == before) spot else if (other == spot) before else other,
      ]),
    );
  }

  /// Returns an updated copy of this board state. Of the [characters], a new
  /// one lies on [newSpot], or on the first free spot.
  ///
  /// What leaves the [hand] is no longer in [shownInHand]. Where nobody sees
  /// which card leaves, use [withoutShown], too.
  PlayerBoardState copyWith({
    CardInstance? leader,
    List<CardInstance>? characters,
    int? newSpot,
    List<int>? characterSpots,
    CardInstance? stage,
    bool clearStage = false,
    int? activeEnergy,
    int? restedEnergy,
    int? energyDeck,
    List<CardInstance>? deck,
    List<CardInstance>? hand,
    List<String>? shownInHand,
    List<CardInstance>? life,
    List<CardInstance>? trash,
  }) => PlayerBoardState._shared(
    seat: seat,
    leader: leader ?? this.leader,
    characters: _frozenOr(characters, this.characters),
    characterSpots: characters == null
        ? characterSpots ?? this.characterSpots
        : _spotsAfter(
            this.characters,
            this.characterSpots,
            characters,
            chosen: newSpot,
          ),
    stage: clearStage ? null : (stage ?? this.stage),
    activeEnergy: activeEnergy ?? this.activeEnergy,
    restedEnergy: restedEnergy ?? this.restedEnergy,
    energyDeck: energyDeck ?? this.energyDeck,
    deck: _frozenOr(deck, this.deck),
    hand: _frozenOr(hand, this.hand),
    shownInHand:
        shownInHand ??
        (hand == null || this.shownInHand.isEmpty
            ? this.shownInHand
            : _stillShown(hand)),
    life: _frozenOr(life, this.life),
    trash: _frozenOr(trash, this.trash),
  );

  /// [shownInHand] without the cards that are not in [next] any more.
  List<String> _stillShown(List<CardInstance> next) {
    final kept = {for (final card in next) card.instanceId};
    final shown = [...shownInHand];
    for (final card in hand) {
      if (!kept.contains(card.instanceId)) shown.remove(card.cardId);
    }
    return shown;
  }

  /// This board once everybody has seen all of [cards] in its hand.
  PlayerBoardState withShown(Iterable<CardInstance> cards) {
    final more = [for (final card in cards) card.cardId];
    // The same card can be shown again.
    shownInHand.forEach(more.remove);
    return more.isEmpty
        ? this
        : copyWith(shownInHand: [...shownInHand, ...more]);
  }

  /// This board once nobody but its owner knows what is in its hand.
  PlayerBoardState get withoutShown =>
      shownInHand.isEmpty ? this : copyWith(shownInHand: const []);
}

/// Queued triggered ability waiting to resolve deterministically.
@immutable
class PendingTrigger {
  /// Creates a [PendingTrigger].
  PendingTrigger({
    required this.controller,
    required this.sourceInstanceId,
    required this.sourceCardId,
    required this.abilityId,
    required this.trigger,
    required List<EffectStep> effects,
    List<AbilityCost> costs = const [],
    List<AbilityCondition> conditions = const [],
    this.energyRequired = 0,
    this.oncePerTurn = false,
    this.optional = false,
    this.saves,
    List<String> savesToo = const [],
    this.delayed = false,
    this.isNext = false,
  }) : effects = List.unmodifiable(effects),
       savesToo = List.unmodifiable(savesToo),
       costs = List.unmodifiable(costs),
       conditions = List.unmodifiable(conditions);

  /// Decodes a [PendingTrigger] from JSON.
  factory PendingTrigger.fromJson(Map<String, Object?> json) => PendingTrigger(
    controller: PlayerSeat.fromName(json['controller']! as String),
    sourceInstanceId: json['sourceInstanceId']! as String,
    sourceCardId: json['sourceCardId']! as String,
    abilityId: json['abilityId']! as String,
    trigger: AbilityTrigger.fromName(json['trigger']! as String),
    effects: [
      for (final raw in (json['effects'] as List<Object?>?) ?? const [])
        EffectStep.fromJson((raw! as Map).cast<String, Object?>()),
    ],
    costs: [
      for (final raw in (json['costs'] as List<Object?>?) ?? const [])
        AbilityCost.fromJson((raw! as Map).cast<String, Object?>()),
    ],
    conditions: [
      for (final raw in (json['conditions'] as List<Object?>?) ?? const [])
        AbilityCondition.fromJson((raw! as Map).cast<String, Object?>()),
    ],
    energyRequired: (json['energyRequired'] as int?) ?? 0,
    oncePerTurn: (json['oncePerTurn'] as bool?) ?? false,
    optional: (json['optional'] as bool?) ?? false,
    saves: json['saves'] as String?,
    savesToo: [...?(json['savesToo'] as List<Object?>?)?.cast<String>()],
    delayed: json['delayed'] as bool? ?? false,
    isNext: json['isNext'] as bool? ?? false,
  );

  /// Seat controlling the triggered ability.
  final PlayerSeat controller;

  /// Card instance that owns the triggered ability.
  final String sourceInstanceId;

  /// Printing ID of the source card.
  final String sourceCardId;

  /// Ability identifier on the source card.
  final String abilityId;

  /// Timing window that queued this trigger.
  final AbilityTrigger trigger;

  /// Effect steps to execute when this trigger resolves.
  final List<EffectStep> effects;

  /// Optional costs to pay when this trigger resolves.
  final List<AbilityCost> costs;

  /// Conditions re-checked when this trigger resolves.
  final List<AbilityCondition> conditions;

  /// Required attached Energy re-checked when this trigger resolves.
  final int energyRequired;

  /// Whether this trigger is marked `[Once Per Turn]`.
  final bool oncePerTurn;

  /// Whether the player still has to be asked.
  final bool optional;

  /// The card that stays in play if this resolves, for an ability that replaces
  /// how it leaves.
  final String? saves;

  /// The others that would leave with [saves] and stay, too.
  final List<String> savesToo;

  /// All cards that stay in play if this resolves, except one that pays for it.
  List<String> get allSaved => [?saves, ...savesToo];

  /// Whether [other] is the same ability and does the same. One that does
  /// something with the card that it saves does not, for another card.
  bool doesTheSameAs(PendingTrigger other) =>
      sourceInstanceId == other.sourceInstanceId &&
      sourceCardId == other.sourceCardId &&
      abilityId == other.abilityId &&
      jsonEncode([costs, effects]) == jsonEncode([other.costs, other.effects]);

  /// This replacement for the cards [ids] as well.
  PendingTrigger savingToo(List<String> ids) => _with(savesToo: ids);

  /// Whether its ability has started already and put this off. Then it happens
  /// even without its source.
  final bool delayed;

  /// Whether it goes on with what has begun already, such as the rest of an
  /// ability. Then no player can put another one before it.
  final bool isNext;

  /// This, before all that a player could put into another order.
  PendingTrigger get asNext => _with(isNext: true);

  /// This life trigger if its card is in the hand of its player.
  PendingTrigger get fromHand => _with(effects: asFromHand(effects));

  PendingTrigger _with({
    List<EffectStep>? effects,
    List<String>? savesToo,
    bool? isNext,
  }) => PendingTrigger(
    controller: controller,
    sourceInstanceId: sourceInstanceId,
    sourceCardId: sourceCardId,
    abilityId: abilityId,
    trigger: trigger,
    effects: effects ?? this.effects,
    costs: costs,
    conditions: conditions,
    energyRequired: energyRequired,
    oncePerTurn: oncePerTurn,
    optional: optional,
    saves: saves,
    savesToo: savesToo ?? this.savesToo,
    delayed: delayed,
    isNext: isNext ?? this.isNext,
  );

  /// This without a card that it could be about.
  PendingTrigger withoutCard(String id) => PendingTrigger(
    controller: controller,
    sourceInstanceId: sourceInstanceId == id ? '' : sourceInstanceId,
    sourceCardId: sourceCardId,
    abilityId: abilityId,
    trigger: trigger,
    effects: withoutChosen(effects, id),
    delayed: delayed,
    isNext: isNext,
  );

  /// Encodes this trigger to JSON for authoritative snapshots.
  Map<String, Object?> toJson() => {
    'controller': controller.name,
    'sourceInstanceId': sourceInstanceId,
    'sourceCardId': sourceCardId,
    'abilityId': abilityId,
    'trigger': trigger.name,
    'effects': [for (final e in effects) e.toJson()],
    if (costs.isNotEmpty) 'costs': [for (final c in costs) c.toJson()],
    if (conditions.isNotEmpty)
      'conditions': [for (final c in conditions) c.toJson()],
    if (energyRequired > 0) 'energyRequired': energyRequired,
    if (oncePerTurn) 'oncePerTurn': true,
    if (optional) 'optional': true,
    if (saves != null) 'saves': saves,
    if (savesToo.isNotEmpty) 'savesToo': savesToo,
    if (delayed) 'delayed': true,
    if (isNext) 'isNext': true,
  };
}

/// Cards that are about to leave play, while players may still have something
/// else happen instead.
@immutable
class const PendingRemoval({
  required final PlayerSeat controller,
  required final String sourceInstanceId,
  required final String abilityId,

  /// What removes them, or `null` if they lost a battle.
  required final EffectStep? effect,

  /// All cards that [effect] is applied to.
  required final List<String> targetIds,

  /// Those of them that have to leave play for that.
  required final Set<String> leaving,

  /// The replacements that were offered already.
  final Set<String> offered = const {},

  /// What the same ability does after that.
  final List<EffectStep> remainingEffects = const [],

  /// What [GameState.moved] was before any replacement was used.
  final int moved = 0,

  /// Whether no card is removed, but the Leader in [targetIds] takes damage.
  final bool isDamage = false,
}) {
  /// Whether they are K.O.'d, and do not just leave.
  bool get isKo => !isDamage && (effect == null || effect is KoTargetEffect);

  /// What can replace this.
  List<AbilityTrigger> get replacements => [
    if (isDamage)
      .insteadOfDamage
    else if (effect is RestTargetEffect)
      .insteadOfRest
    else ...[
      if (isKo) .insteadOfKo,
      .insteadOfLeaving,
    ],
  ];

  /// What [offered] says of the ability [abilityId] of the card [sourceId], if
  /// it can save the card [saved].
  static String keyOf(String saved, String sourceId, String abilityId) =>
      '$saved $sourceId $abilityId';

  /// The cards that the ability [abilityId] of [sourceId] saves, which its
  /// player has used and may still have to pay for.
  Iterable<String> savedBy(String sourceId, String abilityId) => leaving.where(
    (id) =>
        !targetIds.contains(id) &&
        offered.contains(keyOf(id, sourceId, abilityId)),
  );

  /// This removal after the replacements [keys] were offered.
  PendingRemoval offering(Iterable<String> keys) =>
      _with(offered: {...offered, ...keys});

  /// This removal without the cards [ids], which stay in play.
  PendingRemoval sparing(List<String> ids) => _with(
    targetIds: [
      for (final id in targetIds)
        if (!ids.contains(id)) id,
    ],
  );

  PendingRemoval _with({List<String>? targetIds, Set<String>? offered}) =>
      PendingRemoval(
        controller: controller,
        sourceInstanceId: sourceInstanceId,
        abilityId: abilityId,
        effect: effect,
        targetIds: targetIds ?? this.targetIds,
        leaving: leaving,
        offered: offered ?? this.offered,
        remainingEffects: remainingEffects,
        moved: moved,
        isDamage: isDamage,
      );
}

/// A place to keep a result that is asked for many times in one state.
@internal
class StateNotes {
  Object? continuous;
}

/// Complete authoritative state of a 1v1 Corsair card battle match.
@immutable
class GameState implements MatchView {
  /// Creates a [GameState].
  GameState({
    required this.matchId,
    required this.turnNumber,
    required this.firstPlayer,
    required this.activePlayer,
    required this.phase,
    required this.p1,
    required this.p2,
    required this.rngState,
    required this.sequence,
    this.turnPoint,
    this.battle,
    List<StatModifier> powerModifiers = const [],
    List<StatModifier> costModifiers = const [],
    List<KeywordModifier> keywordModifiers = const [],
    List<Restriction> restrictions = const [],
    this.pendingPrompt,
    List<PendingTrigger> pendingTriggers = const [],
    List<PendingRemoval> pendingRemovals = const [],
    List<PendingTrigger> atEndOfTurn = const [],
    List<PendingTrigger> atOpponentsMain = const [],
    this.turnEnding = false,
    this.nextTurnOf,
    this.handsTrashed = const {},
    this.remembered = const {},
    this.moved = 0,
    this.abilitySteps = 0,
    this.choosers = const {},
    this.choosersPlace = false,
    this.placesAtOnce = false,
    this.choosersOrder = false,
    this.splitsEnds = false,
    this.skipsWhenFull = false,
    this.unplaced = const [],
    this.winner,
    this.endReason,
    List<GameLogEntry> log = const [],
    this.mark,
  }) : notes = StateNotes(),
       powerModifiers = List.unmodifiable(powerModifiers),
       costModifiers = List.unmodifiable(costModifiers),
       keywordModifiers = List.unmodifiable(keywordModifiers),
       restrictions = List.unmodifiable(restrictions),
       pendingTriggers = List.unmodifiable(pendingTriggers),
       pendingRemovals = List.unmodifiable(pendingRemovals),
       atEndOfTurn = List.unmodifiable(atEndOfTurn),
       atOpponentsMain = List.unmodifiable(atOpponentsMain),
       log = List.unmodifiable(log);

  /// Takes the lists as they are, because nobody can change them.
  GameState._shared({
    required this.matchId,
    required this.turnNumber,
    required this.firstPlayer,
    required this.activePlayer,
    required this.phase,
    required this.turnPoint,
    required this.p1,
    required this.p2,
    required this.battle,
    required this.powerModifiers,
    required this.costModifiers,
    required this.keywordModifiers,
    required this.restrictions,
    required this.pendingPrompt,
    required this.pendingTriggers,
    required this.pendingRemovals,
    required this.atEndOfTurn,
    required this.atOpponentsMain,
    required this.turnEnding,
    required this.nextTurnOf,
    required this.handsTrashed,
    required this.remembered,
    required this.moved,
    required this.abilitySteps,
    required this.choosers,
    required this.choosersPlace,
    required this.placesAtOnce,
    required this.choosersOrder,
    required this.splitsEnds,
    required this.skipsWhenFull,
    required this.unplaced,
    required this.rngState,
    required this.sequence,
    required this.winner,
    required this.endReason,
    required this.log,
    required this.mark,
    required this.notes,
  });

  /// Match identifier.
  final String matchId;

  /// 1-based match turn counter (1 = first player's 1st turn, 2 = second
  /// player's 1st turn, 3 = first player's 2nd turn, ...).
  @override
  final int turnNumber;

  /// Seat that goes first (decided during setup).
  final PlayerSeat firstPlayer;

  /// Seat whose turn is currently active.
  @override
  final PlayerSeat activePlayer;

  /// Current lifecycle/turn phase.
  final TurnPhase phase;

  /// Where the turn is, or `null` for its first phase in which the player acts.
  final PhasePoint? turnPoint;

  /// Board state for Player 1.
  final PlayerBoardState p1;

  /// Board state for Player 2.
  final PlayerBoardState p2;

  /// Active battle if combat is currently underway in the Main Phase.
  @override
  final ActiveBattle? battle;

  /// Active temporary power modifiers.
  @override
  final List<StatModifier> powerModifiers;

  /// Active temporary cost modifiers.
  @override
  final List<StatModifier> costModifiers;

  /// Active temporary keyword modifiers.
  @override
  final List<KeywordModifier> keywordModifiers;

  /// What players may not do with some of their cards at the moment.
  @override
  final List<Restriction> restrictions;

  /// Interactive choice blocking normal phase actions until resolved.
  final PendingPrompt? pendingPrompt;

  /// FIFO queue of triggered abilities awaiting deterministic resolution.
  final List<PendingTrigger> pendingTriggers;

  /// Cards about to leave play, the most urgent last. They come before
  /// [pendingTriggers].
  final List<PendingRemoval> pendingRemovals;

  /// What abilities have put off until the end of this turn.
  final List<PendingTrigger> atEndOfTurn;

  /// What abilities have put off until the opponent of their controller can act
  /// in their own turn.
  final List<PendingTrigger> atOpponentsMain;

  /// Whether the last phase of the turn is over, and only those are left.
  final bool turnEnding;

  /// Who takes the turn after this one, if an effect says so.
  final PlayerSeat? nextTurnOf;

  @override
  final Set<PlayerSeat> handsTrashed;
  @override
  final Set<TurnMemory> remembered;

  /// How many cards the last effect that does so has moved, K.O.'d, or drawn.
  /// See [Known.moved].
  final int moved;

  /// How many abilities have happened without a choice but that of their order.
  /// Those that start each other forever have to stop even if a player is asked
  /// for that each time.
  final int abilitySteps;

  /// The players who choose a target themselves even if only one fits. See
  /// `MatchTerms.choosers`.
  final Set<PlayerSeat> choosers;

  /// Whether [choosers] are asked for the spot of a Character that an effect
  /// plays. See `MatchTerms.choosersPlace`.
  final bool choosersPlace;

  /// Whether they are asked before the rest of the effect. See
  /// `MatchTerms.placesAtOnce`.
  final bool placesAtOnce;

  /// Whether [choosers] are asked for the order of the cards that a search puts
  /// at the bottom of the deck. See `MatchTerms.choosersOrder`.
  final bool choosersOrder;

  /// Whether cards can be split between the top and the bottom of a pile. See
  /// `MatchTerms.splitsEnds`.
  final bool splitsEnds;

  /// Whether a [PlayFromTrashEffect] does nothing if the board is full. See
  /// `MatchTerms.skipsWhenFull`.
  final bool skipsWhenFull;

  /// The Characters that effects have played for [choosers], who have not been
  /// asked for their spots yet.
  final List<String> unplaced;

  /// Deterministic 32-bit PRNG state for subsequent shuffles.
  final int rngState;

  /// Monotonic action sequence counter.
  final int sequence;

  /// Winning seat when [phase] is [TurnPhase.gameOver].
  final PlayerSeat? winner;

  /// Reason the match ended when [phase] is [TurnPhase.gameOver].
  final EndReason? endReason;

  /// Everything that has happened, with hidden cards. What a player may know of
  /// it is in the projected state.
  final List<GameLogEntry> log;

  /// Up to where [log] is complete, while the engine is at work. Without one,
  /// nothing is written into it.
  final LogMark? mark;

  /// What `MatchRules` has worked out for this state, which never changes.
  @internal
  final StateNotes notes;

  /// Whether this match has ended.
  bool get isGameOver => phase == .gameOver;

  /// The player whose move the match waits for, or `null` once it is over.
  PlayerSeat? get waitsFor => isGameOver
      ? null
      : pendingPrompt?.player ?? battle?.defenderSeat ?? activePlayer;

  /// Returns the board owned by [seat].
  @override
  PlayerBoardState boardOf(PlayerSeat seat) => seat == .p1 ? p1 : p2;

  /// Returns an updated copy of this state.
  GameState copyWith({
    int? turnNumber,
    PlayerSeat? firstPlayer,
    PlayerSeat? activePlayer,
    TurnPhase? phase,
    PhasePoint? turnPoint,
    PlayerBoardState? p1,
    PlayerBoardState? p2,
    ActiveBattle? battle,
    bool clearBattle = false,
    List<StatModifier>? powerModifiers,
    List<StatModifier>? costModifiers,
    List<KeywordModifier>? keywordModifiers,
    List<Restriction>? restrictions,
    PendingPrompt? pendingPrompt,
    bool clearPrompt = false,
    List<PendingTrigger>? pendingTriggers,
    List<PendingRemoval>? pendingRemovals,
    List<PendingTrigger>? atEndOfTurn,
    List<PendingTrigger>? atOpponentsMain,
    bool? turnEnding,
    PlayerSeat? nextTurnOf,
    bool clearNextTurnOf = false,
    Set<PlayerSeat>? handsTrashed,
    Set<TurnMemory>? remembered,
    int? moved,
    int? abilitySteps,
    Set<PlayerSeat>? choosers,
    bool? choosersPlace,
    bool? placesAtOnce,
    bool? choosersOrder,
    bool? splitsEnds,
    bool? skipsWhenFull,
    List<String>? unplaced,
    int? rngState,
    int? sequence,
    PlayerSeat? winner,
    EndReason? endReason,
    List<GameLogEntry>? log,
    LogMark? mark,
    bool clearMark = false,
  }) => GameState._shared(
    matchId: matchId,
    turnNumber: turnNumber ?? this.turnNumber,
    firstPlayer: firstPlayer ?? this.firstPlayer,
    activePlayer: activePlayer ?? this.activePlayer,
    phase: phase ?? this.phase,
    turnPoint: turnPoint ?? this.turnPoint,
    p1: p1 ?? this.p1,
    p2: p2 ?? this.p2,
    battle: clearBattle ? null : (battle ?? this.battle),
    powerModifiers: _frozenOr(powerModifiers, this.powerModifiers),
    costModifiers: _frozenOr(costModifiers, this.costModifiers),
    keywordModifiers: _frozenOr(keywordModifiers, this.keywordModifiers),
    restrictions: _frozenOr(restrictions, this.restrictions),
    pendingPrompt: clearPrompt ? null : (pendingPrompt ?? this.pendingPrompt),
    pendingTriggers: _frozenOr(pendingTriggers, this.pendingTriggers),
    pendingRemovals: _frozenOr(pendingRemovals, this.pendingRemovals),
    atEndOfTurn: _frozenOr(atEndOfTurn, this.atEndOfTurn),
    atOpponentsMain: _frozenOr(atOpponentsMain, this.atOpponentsMain),
    turnEnding: turnEnding ?? this.turnEnding,
    nextTurnOf: clearNextTurnOf ? null : (nextTurnOf ?? this.nextTurnOf),
    handsTrashed: handsTrashed ?? this.handsTrashed,
    remembered: remembered ?? this.remembered,
    moved: moved ?? this.moved,
    abilitySteps: abilitySteps ?? this.abilitySteps,
    choosers: choosers ?? this.choosers,
    choosersPlace: choosersPlace ?? this.choosersPlace,
    placesAtOnce: placesAtOnce ?? this.placesAtOnce,
    choosersOrder: choosersOrder ?? this.choosersOrder,
    splitsEnds: splitsEnds ?? this.splitsEnds,
    skipsWhenFull: skipsWhenFull ?? this.skipsWhenFull,
    unplaced: _frozenOr(unplaced, this.unplaced),
    rngState: rngState ?? this.rngState,
    sequence: sequence ?? this.sequence,
    winner: winner ?? this.winner,
    endReason: endReason ?? this.endReason,
    log: _frozenOr(log, this.log),
    mark: clearMark ? null : (mark ?? this.mark),
    // What is in the notes has nothing to do with the other parts.
    notes:
        turnNumber == null &&
            activePlayer == null &&
            p1 == null &&
            p2 == null &&
            battle == null &&
            !clearBattle &&
            powerModifiers == null &&
            costModifiers == null &&
            keywordModifiers == null &&
            handsTrashed == null &&
            remembered == null
        ? notes
        : StateNotes(),
  );

  /// Replaces the board for [seat] with [board].
  GameState withBoard(PlayerSeat seat, PlayerBoardState board) =>
      seat == .p1 ? copyWith(p1: board) : copyWith(p2: board);
}
