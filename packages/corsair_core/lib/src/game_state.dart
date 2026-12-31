import 'dart:convert';

import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_catalog.dart'
    show CardAttribute, CardCatalog, CardDefinition, CardKeyword, CardType;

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

/// Interactive choice required from a specific player before gameplay resumes.
@immutable
sealed class PendingPrompt {
  const PendingPrompt();

  /// Seat that must answer this prompt.
  PlayerSeat get player;

  /// Encodes this prompt to JSON.
  Map<String, Object?> toJson();
}

/// RPS/roll winner decides whether to go first or second.
@immutable
final class const ChooseTurnOrderPrompt({
  @override required final PlayerSeat player,
}) extends PendingPrompt {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'chooseTurnOrder',
    'player': player.name,
  };
}

/// Player chooses whether to keep or mulligan their opening 5-card hand.
@immutable
final class const MulliganPrompt({@override required final PlayerSeat player})
    extends PendingPrompt {
  @override
  Map<String, Object?> toJson() => {'kind': 'mulligan', 'player': player.name};
}

/// Player decides whether an optional ability resolves, before paying for it, or
/// which one of several comes first.
@immutable
final class const ConfirmAbilityPrompt(
  /// The ability that waits for the answer. It is the first one of [all].
  final PendingTrigger trigger, {

  /// What else the player could let happen first, because it waits at the same
  /// time. All of them are still among the `pendingTriggers`.
  final List<PendingTrigger> others = const [],
}) extends PendingPrompt {
  /// Those that the player chooses from, in the order of the board.
  List<PendingTrigger> get all => [trigger, ...others];

  /// Whether the player can say no to [trigger].
  bool get canRefuse => others.isEmpty || trigger.optional;

  /// Whether the player can say no to one of [all].
  bool get canRefuseAny => canRefuse || others.any((t) => t.optional);

  @override
  PlayerSeat get player => trigger.controller;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'confirmAbility',
    'player': player.name,
    'trigger': trigger.toJson(),
    if (others.isNotEmpty) 'others': [for (final t in others) t.toJson()],
  };
}

/// Player chooses up to [maxTargets] card instances to resolve [pendingEffect].
@immutable
final class SelectTargetsPrompt extends PendingPrompt {
  /// Creates a [SelectTargetsPrompt].
  SelectTargetsPrompt({
    required this.player,
    required this.sourceInstanceId,
    required this.abilityId,
    required List<String> candidateInstanceIds,
    required this.minTargets,
    required this.maxTargets,
    required this.pendingEffect,
    List<EffectStep> remainingEffects = const [],
    PlayerSeat? controller,
  }) : controller = controller ?? player,
       candidateInstanceIds = List.unmodifiable(candidateInstanceIds),
       remainingEffects = List.unmodifiable(remainingEffects);

  @override
  final PlayerSeat player;

  /// Whose ability it is, if that is not the [player] who chooses.
  final PlayerSeat controller;

  /// Card instance whose ability is resolving.
  final String sourceInstanceId;

  /// Ability identifier being resolved.
  final String abilityId;

  /// Legal target instance IDs the player may pick from.
  final List<String> candidateInstanceIds;

  /// Minimum number of targets that must be chosen.
  final int minTargets;

  /// Maximum number of targets that may be chosen.
  final int maxTargets;

  /// Effect step waiting on target selection.
  final EffectStep pendingEffect;

  /// Subsequent effect steps queued after [pendingEffect].
  final List<EffectStep> remainingEffects;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'selectTargets',
    'player': player.name,
    'sourceInstanceId': sourceInstanceId,
    'abilityId': abilityId,
    'candidateInstanceIds': candidateInstanceIds,
    'minTargets': minTargets,
    'maxTargets': maxTargets,
    'pendingEffect': pendingEffect.toJson(),
    if (controller != player) 'controller': controller.name,
  };
}

/// Whether [prompt] only asks where a Character is to lie, which makes no
/// difference to anything.
bool asksForSpot(PendingPrompt? prompt) =>
    prompt is ChooseOptionPrompt && prompt.spots != null;

/// Player picks one of several things that an ability can do.
@immutable
final class const ChooseOptionPrompt({
  @override required final PlayerSeat player,

  /// Whose ability it is.
  required final PlayerSeat controller,
  required final String sourceInstanceId,
  required final String abilityId,

  /// What the player reads. The last one is the one to take without an answer.
  required final List<String> labels,

  /// What each of [labels] does. Clients do not get it.
  final List<List<EffectStep>> options = const [],
  final List<EffectStep> remainingEffects = const [],

  /// Whether [labels] are numbers of the same thing, the most first and none
  /// last. See [CountedEffect.upTo].
  final bool howMany = false,

  /// The card that the answer is about, if the player chose one before: it gets
  /// that many, or goes there. [labels] do not name it, so clients have to show
  /// which one it is.
  final String? targetId,

  /// If this asks where the Character [targetId] is to lie, which an effect has
  /// just played: the spot behind each of [labels]. The last one is where it is
  /// now. See [BoardView.characterSpots].
  final List<int>? spots,
}) extends PendingPrompt {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'chooseOption',
    'player': player.name,
    'controller': controller.name,
    'sourceInstanceId': sourceInstanceId,
    'abilityId': abilityId,
    'labels': labels,
    if (howMany) 'howMany': true,
    if (targetId != null) 'targetId': targetId,
    'spots': ?spots,
  };
}

/// Player inspects top-deck cards and picks up to 1 eligible card to add to
/// hand; remaining cards return to the bottom of the deck.
@immutable
final class SelectFromRevealedPrompt extends PendingPrompt {
  /// Creates a [SelectFromRevealedPrompt].
  SelectFromRevealedPrompt({
    required this.player,
    required this.sourceInstanceId,
    required List<CardInstance> revealedCards,
    required List<String> eligibleInstanceIds,
    this.abilityId = 'search',
    this.picksLeft = 1,
    this.search,
    List<EffectStep> remainingEffects = const [],
  }) : revealedCards = List.unmodifiable(revealedCards),
       eligibleInstanceIds = List.unmodifiable(eligibleInstanceIds),
       remainingEffects = List.unmodifiable(remainingEffects);

  @override
  final PlayerSeat player;

  /// Card instance that initiated the search.
  final String sourceInstanceId;

  /// The ability that searches. Clients do not get it.
  final String abilityId;

  /// Cards revealed from the top of [player]'s deck (hidden from opponent!).
  final List<CardInstance> revealedCards;

  /// Subset of [revealedCards] instance IDs matching the search filter.
  final List<String> eligibleInstanceIds;

  /// How many cards the player may still take, one after the other.
  final int picksLeft;

  /// What to do with the cards. Clients do not get it.
  final SearchTopDeckEffect? search;

  /// Remaining ability steps after search finishes.
  final List<EffectStep> remainingEffects;

  @override
  Map<String, Object?> toJson() => {
    'kind': 'selectFromRevealed',
    'player': player.name,
    'sourceInstanceId': sourceInstanceId,
    'revealedCards': [for (final c in revealedCards) c.toJson()],
    'eligibleInstanceIds': eligibleInstanceIds,
    if (picksLeft != 1) 'picksLeft': picksLeft,
  };
}

/// Player looks at the top [cards] of a pile, and puts each back on the top or
/// the bottom. Or they order the last cards of a deck, see [atBottom]. The cards
/// stay on the pile meanwhile.
@immutable
final class const ArrangeCardsPrompt({
  @override required final PlayerSeat player,
  required final String sourceInstanceId,
  required final String abilityId,

  /// Whose pile it is.
  required final PlayerSeat owner,

  /// Whether it is their Life, not their deck.
  required final bool life,

  /// From the top.
  required final List<CardInstance> cards,

  /// Whether cards can go to the bottom.
  required final bool toBottom,

  /// Whether these are the last cards of the deck, which an effect has just put
  /// there, and not the first. Then [toBottom] is `false`.
  final bool atBottom = false,

  /// Whether the first of the cards goes on top of the deck. The
  /// others stay Life cards.
  final bool firstToDeck = false,

  /// Whose ability it is, if not that of [player]. Clients do not get it.
  final PlayerSeat? controller,
  final List<EffectStep> remainingEffects = const [],
}) extends PendingPrompt {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'arrangeCards',
    'player': player.name,
    'sourceInstanceId': sourceInstanceId,
    'abilityId': abilityId,
    'owner': owner.name,
    'life': life,
    'cards': [for (final card in cards) card.toJson()],
    'toBottom': toBottom,
    if (atBottom) 'atBottom': true,
    if (firstToDeck) 'firstToDeck': true,
  };
}

/// Defender took Life damage from a card with a `[Trigger]` ability and chooses
/// whether to activate the Trigger (then trash) or add the card to hand.
@immutable
final class const LifeTriggerPrompt({
  @override required final PlayerSeat player,
  required final CardInstance lifeCard,

  /// Whose effect dealt the damage, or `null` if an attack did.
  final PlayerSeat? effectOf,
}) extends PendingPrompt {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'lifeTrigger',
    'player': player.name,
    'lifeCard': lifeCard.toJson(),
    'effectOf': ?effectOf?.name,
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

/// The parts of a [GameState] as they were when its log was last complete.
@immutable
class const LogMark._({
  required final PlayerBoardState p1,
  required final PlayerBoardState p2,
  required final List<StatModifier> powerModifiers,
  required final List<StatModifier> costModifiers,
  required final List<KeywordModifier> keywordModifiers,
  required final List<Restriction> restrictions,
  required final PendingPrompt? prompt,

  /// Another one in the match means that a deck was shuffled since then.
  required final int rngState,

  /// What did not happen since then, and why. The engine adds to it.
  required final List<String> notes,
}) {
  /// The mark of [state] as it is now.
  factory LogMark.of(GameState state, List<String> notes) => LogMark._(
    p1: state.p1,
    p2: state.p2,
    powerModifiers: state.powerModifiers,
    costModifiers: state.costModifiers,
    keywordModifiers: state.keywordModifiers,
    restrictions: state.restrictions,
    prompt: state.pendingPrompt,
    rngState: state.rngState,
    notes: notes,
  );

  /// The board that [seat] had.
  PlayerBoardState boardOf(PlayerSeat seat) => seat == .p1 ? p1 : p2;

  /// Whether nothing of this has changed in [state].
  bool isOf(GameState state) =>
      identical(p1, state.p1) &&
      identical(p2, state.p2) &&
      identical(powerModifiers, state.powerModifiers) &&
      identical(costModifiers, state.costModifiers) &&
      identical(keywordModifiers, state.keywordModifiers) &&
      identical(restrictions, state.restrictions) &&
      identical(prompt, state.pendingPrompt);
}

/// Something that happened in a match.
///
/// In a [GameState] an entry can have a [hidden] text, which names cards that
/// not everybody sees. `projectGameState` takes it out, so [message],
/// [sourceInstanceId], and [targetInstanceIds] must never tell such a card.
@immutable
class const GameLogEntry({
  required final int sequence,
  required final int turnNumber,
  required final PlayerSeat? actor,
  required final String type,

  /// What everybody may know. Players are called `P1` and `P2` in it, see
  /// [textFor]. Empty if nobody is to see that anything happened.
  required final String message,
  final String? kind,
  final String? sourceInstanceId,
  final List<String> targetInstanceIds = const [],

  /// The ability of the source that did it.
  final String? abilityId,

  /// The same as [message] with everything that is hidden, or `null` if there
  /// is no more to say.
  final String? hidden,

  /// The player who sees [hidden] instead of [message], if any does.
  final PlayerSeat? hiddenFor,

  /// The IDs of the cards that [actor] showed to both players, or that went
  /// from a deck to the trash, where both players see them. Not which copies
  /// they are, because those can go back to where nobody may follow them.
  final List<String> revealedCardIds = const [],
}) {
  /// Decodes a [GameLogEntry] from JSON (lenient for older/newer payloads).
  factory GameLogEntry.fromJson(Map<String, Object?> json) => GameLogEntry(
    sequence: json['sequence']! as int,
    turnNumber: json['turnNumber']! as int,
    actor: switch (json['actor']) {
      final String s => PlayerSeat.fromName(s),
      _ => null,
    },
    type: json['type']! as String,
    message: json['message']! as String,
    kind: switch (json['kind']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    },
    sourceInstanceId: switch (json['sourceInstanceId']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    },
    targetInstanceIds: List.unmodifiable([
      if (json['targetInstanceIds'] case final List<Object?> raw)
        for (final item in raw)
          if (item is String && item.isNotEmpty) item,
    ]),
    abilityId: json['abilityId'] as String?,
    hidden: json['hidden'] as String?,
    hiddenFor: switch (json['hiddenFor']) {
      final String seat => PlayerSeat.fromName(seat),
      _ => null,
    },
    revealedCardIds: List.unmodifiable([
      if (json['revealedCardIds'] case final List<Object?> raw)
        ...raw.whereType<String>(),
    ]),
  );

  static final _player = RegExp(r"\bP([12])\b('s)?");

  /// Everything that is known about it, also what is [hidden].
  String get fullMessage => hidden ?? message;

  /// This entry as [seat] sees it, or somebody who only watches if that is
  /// `null`. `null` if they see nothing of it.
  GameLogEntry? seenBy(PlayerSeat? seat) {
    final text = seat != null && seat == hiddenFor ? fullMessage : message;
    return text.isEmpty
        ? null
        : hidden == null
        ? this
        : GameLogEntry(
            sequence: sequence,
            turnNumber: turnNumber,
            actor: actor,
            type: type,
            message: text,
            kind: kind,
            sourceInstanceId: sourceInstanceId,
            targetInstanceIds: targetInstanceIds,
            abilityId: abilityId,
            revealedCardIds: revealedCardIds,
          );
  }

  /// [message] with names for the players. The one in seat [you] is called
  /// "you".
  String textFor({
    required String p1Handle,
    required String p2Handle,
    PlayerSeat? you,
  }) => partsFor(
    p1Handle: p1Handle,
    p2Handle: p2Handle,
    you: you,
  ).map((part) => part.text).join();

  /// The same as [textFor] in parts, each with the player that it names, if it
  /// names one.
  List<({String text, PlayerSeat? player})> partsFor({
    required String p1Handle,
    required String p2Handle,
    PlayerSeat? you,
  }) {
    final parts = <({String text, PlayerSeat? player})>[];
    var from = 0;
    void plainUntil(int end) {
      if (end > from) {
        parts.add((text: message.substring(from, end), player: null));
      }
    }

    for (final match in _player.allMatches(message)) {
      plainUntil(match.start);
      from = match.end;
      final seat = match[1] == '1' ? PlayerSeat.p1 : PlayerSeat.p2;
      final owns = match[2] != null;
      if (seat == you) {
        final word = owns ? 'your' : 'you';
        parts.add((
          text: match.start == 0 ? 'Y${word.substring(1)}' : word,
          player: seat,
        ));
      } else {
        parts.add((text: seat == .p1 ? p1Handle : p2Handle, player: seat));
        if (owns) parts.add((text: "'s", player: null));
      }
    }
    plainUntil(message.length);
    return parts;
  }

  /// Encodes this entry to JSON.
  Map<String, Object?> toJson() => {
    'sequence': sequence,
    'turnNumber': turnNumber,
    if (actor != null) 'actor': actor!.name,
    'type': type,
    'message': message,
    if (kind != null) 'kind': kind,
    if (sourceInstanceId != null) 'sourceInstanceId': sourceInstanceId,
    if (targetInstanceIds.isNotEmpty) 'targetInstanceIds': targetInstanceIds,
    if (abilityId != null) 'abilityId': abilityId,
    if (hidden != null) 'hidden': hidden,
    if (hiddenFor != null) 'hiddenFor': hiddenFor!.name,
    if (revealedCardIds.isNotEmpty) 'revealedCardIds': revealedCardIds,
  };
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
