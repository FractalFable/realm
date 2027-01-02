import 'package:meta/meta.dart';

import 'ability.dart';
import 'card_catalog.dart';
import 'deck.dart';
import 'game_engine.dart';
import 'game_rules.dart';
import 'game_state.dart';
import 'match_terms.dart';
import 'targeted_cards.dart';

/// Perspective from which an authoritative [GameState] is projected.
enum ViewerRole {
  p1,
  p2,
  spectator;

  /// The [PlayerSeat] owned by this viewer, or `null` for a spectator.
  PlayerSeat? get seat => switch (this) {
    .p1 => .p1,
    .p2 => .p2,
    .spectator => null,
  };

  /// Parses a [ViewerRole] from its wire [name].
  static ViewerRole fromName(String name) => switch (name) {
    'p1' => .p1,
    'p2' => .p2,
    'spectator' => .spectator,
    _ => throw ArgumentError.value(name, 'viewer', 'Unknown ViewerRole.'),
  };
}

/// Wire-safe projection of a single slot in a player's Life Area.
///
/// Face-down Life cards (`faceUp == false`) always omit [cardId], even for
/// their owning player.
@immutable
class const ProjectedLifeSlot({
  required final String instanceId,
  required final bool faceUp,
  final String? cardId,
}) {
  this
    : assert(
        faceUp || cardId == null,
        'Face-down life slot must not expose cardId.',
      );

  /// Decodes a [ProjectedLifeSlot] from JSON.
  factory ProjectedLifeSlot.fromJson(Map<String, Object?> json) {
    final faceUp = (json['faceUp'] as bool?) ?? false;
    return ProjectedLifeSlot(
      instanceId: json['instanceId']! as String,
      faceUp: faceUp,
      cardId: faceUp ? json['cardId'] as String? : null,
    );
  }

  /// Encodes this life slot to JSON, stripping [cardId] if face-down.
  Map<String, Object?> toJson() => {
    'instanceId': instanceId,
    'faceUp': faceUp,
    if (faceUp && cardId != null) 'cardId': cardId,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProjectedLifeSlot &&
          other.instanceId == instanceId &&
          other.faceUp == faceUp &&
          other.cardId == cardId);

  @override
  int get hashCode => Object.hash(instanceId, faceUp, cardId);
}

/// Wire-safe projection of one player's board zones for a specific viewer.
@immutable
class ProjectedPlayerBoard implements BoardView {
  /// Creates an immutable [ProjectedPlayerBoard].
  ProjectedPlayerBoard({
    required this.seat,
    required this.leader,
    required List<CardInstance> characters,
    required this.activeEnergy,
    required this.restedEnergy,
    required this.energyDeck,
    required List<CardInstance> trash,
    required this.deckCount,
    required this.handCount,
    required List<ProjectedLifeSlot> life,
    this.stage,
    List<int>? characterSpots,
    List<String> unplaced = const [],
    List<CardInstance>? visibleHand,
  }) : characters = List.unmodifiable(characters),
       characterSpots = spotsOrFirst(characters.length, characterSpots),
       unplaced = List.unmodifiable(unplaced),
       trash = List.unmodifiable(trash),
       life = List.unmodifiable(life),
       visibleHand = visibleHand == null
           ? null
           : List.unmodifiable(visibleHand);

  /// Decodes a [ProjectedPlayerBoard] from JSON.
  factory ProjectedPlayerBoard.fromJson(Map<String, Object?> json) {
    final rawStage = json['stage'];
    final rawVisibleHand = json['visibleHand'];
    return ProjectedPlayerBoard(
      seat: PlayerSeat.fromName(json['seat']! as String),
      leader: CardInstance.fromJson(_castMap(json['leader'])),
      characters: [
        for (final raw in json['characters']! as List<Object?>)
          CardInstance.fromJson(_castMap(raw)),
      ],
      // An older server does not say it.
      characterSpots: (json['characterSpots'] as List<Object?>?)?.cast<int>(),
      unplaced: (json['unplaced'] as List<Object?>? ?? const []).cast(),
      stage: rawStage == null
          ? null
          : CardInstance.fromJson(_castMap(rawStage)),
      activeEnergy: (json['activeEnergy'] ?? json['activeDon'])! as int,
      restedEnergy: (json['restedEnergy'] ?? json['restedDon'])! as int,
      energyDeck: (json['energyDeck'] ?? json['donDeck'])! as int,
      trash: [
        for (final raw in json['trash']! as List<Object?>)
          CardInstance.fromJson(_castMap(raw)),
      ],
      deckCount: json['deckCount']! as int,
      handCount: json['handCount']! as int,
      life: [
        for (final raw in json['life']! as List<Object?>)
          ProjectedLifeSlot.fromJson(_castMap(raw)),
      ],
      visibleHand: rawVisibleHand == null
          ? null
          : [
              for (final raw in rawVisibleHand as List<Object?>)
                CardInstance.fromJson(_castMap(raw)),
            ],
    );
  }

  /// Seat that owns this board.
  @override
  final PlayerSeat seat;

  /// The player's Leader card.
  @override
  final CardInstance leader;

  /// Characters currently in play.
  @override
  final List<CardInstance> characters;

  @override
  final List<int> characterSpots;

  /// Those of [characters] whose player has not chosen a spot for them yet. They
  /// are in play, but a table shows them only once they have one.
  final List<String> unplaced;

  /// The [characters] that lie on the table.
  late final List<CardInstance> laidCharacters = unplaced.isEmpty
      ? characters
      : [
          for (final card in characters)
            if (!unplaced.contains(card.instanceId)) card,
        ];

  /// The one of [laidCharacters] on [spot], if there is one.
  CardInstance? laidOn(int spot) => switch (characterOn(spot)) {
    final card? when !unplaced.contains(card.instanceId) => card,
    _ => null,
  };

  /// Optional Stage card currently in play.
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

  /// Public Trash pile ordered from oldest to newest.
  @override
  final List<CardInstance> trash;

  /// Number of cards remaining in the Main Deck (contents always hidden).
  @override
  final int deckCount;

  /// Number of cards currently in hand.
  @override
  final int handCount;

  /// Life slots ordered from top (next taken) to bottom.
  final List<ProjectedLifeSlot> life;

  /// Hand contents, non-null ONLY when the viewer owns [seat].
  final List<CardInstance>? visibleHand;

  /// This board once [amount] active Energy is given to its card [instanceId].
  ProjectedPlayerBoard _giving(String instanceId, int amount) {
    CardInstance given(CardInstance card) => card.instanceId == instanceId
        ? card.copyWith(attachedEnergy: card.attachedEnergy + amount)
        : card;
    return ProjectedPlayerBoard(
      seat: seat,
      leader: given(leader),
      characters: [for (final card in characters) given(card)],
      characterSpots: characterSpots,
      unplaced: unplaced,
      stage: stage,
      activeEnergy: activeEnergy - amount,
      restedEnergy: restedEnergy,
      energyDeck: energyDeck,
      trash: trash,
      deckCount: deckCount,
      handCount: handCount,
      life: life,
      visibleHand: visibleHand,
    );
  }

  @override
  int get lifeCount => life.length;

  @override
  List<bool> get lifeFaceUp => [for (final slot in life) slot.faceUp];

  @override
  List<CardInstance> get knownHand => visibleHand ?? const [];

  /// Encodes this projected board to JSON.
  Map<String, Object?> toJson() => {
    'seat': seat.name,
    'leader': leader.toJson(),
    'characters': [for (final c in characters) c.toJson()],
    'characterSpots': characterSpots,
    if (unplaced.isNotEmpty) 'unplaced': unplaced,
    if (stage != null) 'stage': stage!.toJson(),
    'activeEnergy': activeEnergy,
    'restedEnergy': restedEnergy,
    'energyDeck': energyDeck,
    'trash': [for (final c in trash) c.toJson()],
    'deckCount': deckCount,
    'handCount': handCount,
    'life': [for (final slot in life) slot.toJson()],
    if (visibleHand != null)
      'visibleHand': [for (final c in visibleHand!) c.toJson()],
  };
}

/// Wire-safe representation of a [PendingPrompt] for a specific viewer.
@immutable
sealed class ProjectedPrompt {
  const ProjectedPrompt();

  /// Decodes a [ProjectedPrompt] from JSON.
  factory ProjectedPrompt.fromJson(Map<String, Object?> json) {
    final kind = json['kind']! as String;
    final player = PlayerSeat.fromName(json['player']! as String);
    return switch (kind) {
      'waitingOnOpponent' => WaitingOnOpponentPrompt(player: player),
      'chooseTurnOrder' => VisiblePrompt(ChooseTurnOrderPrompt(player: player)),
      'mulligan' => VisiblePrompt(MulliganPrompt(player: player)),
      'lifeTrigger' => VisiblePrompt(
        LifeTriggerPrompt(
          player: player,
          lifeCard: CardInstance.fromJson(_castMap(json['lifeCard'])),
          effectOf: switch (json['effectOf']) {
            final String seat => PlayerSeat.fromName(seat),
            _ => null,
          },
        ),
      ),
      'confirmAbility' => VisiblePrompt(
        ConfirmAbilityPrompt(
          PendingTrigger.fromJson(_castMap(json['trigger'])),
          others: [
            for (final raw in (json['others'] as List<Object?>?) ?? const [])
              PendingTrigger.fromJson(_castMap(raw)),
          ],
        ),
      ),
      'selectTargets' => VisiblePrompt(
        SelectTargetsPrompt(
          player: player,
          sourceInstanceId: json['sourceInstanceId']! as String,
          abilityId: json['abilityId']! as String,
          candidateInstanceIds: [
            for (final id in json['candidateInstanceIds']! as List<Object?>)
              id! as String,
          ],
          minTargets: json['minTargets']! as int,
          maxTargets: json['maxTargets']! as int,
          pendingEffect: EffectStep.fromJson(_castMap(json['pendingEffect'])),
          controller: switch (json['controller']) {
            final String seat => PlayerSeat.fromName(seat),
            _ => null,
          },
        ),
      ),
      'chooseOption' => VisiblePrompt(
        ChooseOptionPrompt(
          player: player,
          controller: PlayerSeat.fromName(json['controller']! as String),
          sourceInstanceId: json['sourceInstanceId']! as String,
          abilityId: json['abilityId']! as String,
          labels: [
            for (final label in json['labels']! as List<Object?>)
              label! as String,
          ],
          howMany: json['howMany'] == true,
          targetId: json['targetId'] as String?,
          spots: (json['spots'] as List<Object?>?)?.cast<int>(),
        ),
      ),
      'arrangeCards' => VisiblePrompt(
        ArrangeCardsPrompt(
          player: player,
          sourceInstanceId: json['sourceInstanceId']! as String,
          abilityId: json['abilityId']! as String,
          owner: PlayerSeat.fromName(json['owner']! as String),
          life: json['life']! as bool,
          cards: [
            for (final raw in json['cards']! as List<Object?>)
              CardInstance.fromJson(_castMap(raw)),
          ],
          toBottom: json['toBottom']! as bool,
          atBottom: json['atBottom'] as bool? ?? false,
          firstToDeck: json['firstToDeck'] as bool? ?? false,
        ),
      ),
      'selectFromRevealed' => VisiblePrompt(
        SelectFromRevealedPrompt(
          player: player,
          sourceInstanceId: json['sourceInstanceId']! as String,
          revealedCards: [
            for (final raw in json['revealedCards']! as List<Object?>)
              CardInstance.fromJson(_castMap(raw)),
          ],
          eligibleInstanceIds: [
            for (final id in json['eligibleInstanceIds']! as List<Object?>)
              id! as String,
          ],
          picksLeft: json['picksLeft'] as int? ?? 1,
          takesSeveral: json['takesSeveral'] as bool? ?? false,
          differentNames: json['differentNames'] as bool? ?? false,
          room: json['room'] as int?,
          toLife: json['toLife'] as bool?,
        ),
      ),
      _ => throw ArgumentError.value(kind, 'kind', 'Unknown ProjectedPrompt.'),
    };
  }

  /// Seat that must answer this prompt.
  PlayerSeat get player;

  /// Encodes this prompt to JSON.
  Map<String, Object?> toJson();
}

/// Unredacted [PendingPrompt] visible to the viewer.
@immutable
final class const VisiblePrompt(final PendingPrompt prompt)
    extends ProjectedPrompt {
  @override
  PlayerSeat get player => prompt.player;

  @override
  Map<String, Object?> toJson() => prompt.toJson();
}

/// Redacted prompt emitted when another seat is resolving a prompt that
/// contains private card information (such as revealed top-deck cards or a
/// face-down Life trigger).
@immutable
final class const WaitingOnOpponentPrompt({
  @override required final PlayerSeat player,
}) extends ProjectedPrompt {
  @override
  Map<String, Object?> toJson() => {
    'kind': 'waitingOnOpponent',
    'player': player.name,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is WaitingOnOpponentPrompt && other.player == player);

  @override
  int get hashCode => player.hashCode;
}

/// Public-only projection of a queued [PendingTrigger].
///
/// Omits [sourceInstanceId] and [sourceCardId] if the trigger source resides
/// in a hidden zone (hand, deck, or face-down Life).
@immutable
class const ProjectedPendingTrigger({
  required final PlayerSeat controller,
  required final String abilityId,
  required final AbilityTrigger trigger,
  final String? sourceInstanceId,
  final String? sourceCardId,
}) {
  /// Decodes a [ProjectedPendingTrigger] from JSON.
  factory ProjectedPendingTrigger.fromJson(Map<String, Object?> json) =>
      ProjectedPendingTrigger(
        controller: PlayerSeat.fromName(json['controller']! as String),
        abilityId: json['abilityId']! as String,
        trigger: AbilityTrigger.fromName(json['trigger']! as String),
        sourceInstanceId: json['sourceInstanceId'] as String?,
        sourceCardId: json['sourceCardId'] as String?,
      );

  /// Encodes this projected trigger to JSON.
  Map<String, Object?> toJson() => {
    'controller': controller.name,
    'abilityId': abilityId,
    'trigger': trigger.name,
    if (sourceInstanceId != null) 'sourceInstanceId': sourceInstanceId,
    if (sourceCardId != null) 'sourceCardId': sourceCardId,
  };
}

/// Wire-safe projection of [GameState] tailored to a single [ViewerRole].
///
/// Guarantees that opponent hands, all Main Deck contents, face-down Life
/// card IDs, hidden prompt payloads, and `rngState` are never exposed.
@immutable
class ProjectedGameState implements MatchView {
  /// Creates an immutable [ProjectedGameState].
  ProjectedGameState({
    required this.matchId,
    required this.turnNumber,
    required this.firstPlayer,
    required this.activePlayer,
    required this.phase,
    required this.viewer,
    required this.p1,
    required this.p2,
    required this.sequence,
    this.turnPhaseId,
    this.battle,
    List<StatModifier> powerModifiers = const [],
    List<StatModifier> costModifiers = const [],
    List<KeywordModifier> keywordModifiers = const [],
    List<Restriction> restrictions = const [],
    this.handsTrashed = const {},
    this.remembered = const {},
    this.nextTurnOf,
    this.pendingPrompt,
    List<ProjectedPendingTrigger> pendingTriggers = const [],
    List<String> targetedIds = const [],
    this.winner,
    this.endReason,
    List<GameLogEntry> log = const [],
  }) : powerModifiers = List.unmodifiable(powerModifiers),
       costModifiers = List.unmodifiable(costModifiers),
       keywordModifiers = List.unmodifiable(keywordModifiers),
       restrictions = List.unmodifiable(restrictions),
       pendingTriggers = List.unmodifiable(pendingTriggers),
       targetedIds = List.unmodifiable(targetedIds),
       log = List.unmodifiable(log);

  /// Decodes a [ProjectedGameState] from JSON.
  factory ProjectedGameState.fromJson(
    Map<String, Object?> json,
  ) => ProjectedGameState(
    matchId: json['matchId']! as String,
    turnNumber: json['turnNumber']! as int,
    firstPlayer: PlayerSeat.fromName(json['firstPlayer']! as String),
    activePlayer: PlayerSeat.fromName(json['activePlayer']! as String),
    phase: TurnPhase.fromName(json['phase']! as String),
    viewer: ViewerRole.fromName(json['viewer']! as String),
    p1: ProjectedPlayerBoard.fromJson(_castMap(json['p1'])),
    p2: ProjectedPlayerBoard.fromJson(_castMap(json['p2'])),
    turnPhaseId: json['turnPhase'] as String?,
    battle: json['battle'] == null
        ? null
        : ActiveBattle.fromJson(_castMap(json['battle'])),
    powerModifiers: [
      for (final raw in (json['powerModifiers'] as List<Object?>?) ?? const [])
        StatModifier.fromJson(_castMap(raw)),
    ],
    costModifiers: [
      for (final raw in (json['costModifiers'] as List<Object?>?) ?? const [])
        StatModifier.fromJson(_castMap(raw)),
    ],
    keywordModifiers: [
      for (final raw
          in (json['keywordModifiers'] as List<Object?>?) ?? const [])
        KeywordModifier.fromJson(_castMap(raw)),
    ],
    restrictions: [
      for (final raw in (json['restrictions'] as List<Object?>?) ?? const [])
        Restriction.fromJson(_castMap(raw)),
    ],
    handsTrashed: {
      for (final seat in (json['handsTrashed'] as List<Object?>?) ?? const [])
        PlayerSeat.fromName(seat! as String),
    },
    remembered: {
      for (final raw in (json['remembered'] as List<Object?>?) ?? const [])
        turnMemoryFromJson(_castMap(raw)),
    },
    nextTurnOf: json['nextTurnOf'] == null
        ? null
        : PlayerSeat.fromName(json['nextTurnOf']! as String),
    pendingPrompt: json['pendingPrompt'] == null
        ? null
        : ProjectedPrompt.fromJson(_castMap(json['pendingPrompt'])),
    pendingTriggers: [
      for (final raw in (json['pendingTriggers'] as List<Object?>?) ?? const [])
        ProjectedPendingTrigger.fromJson(_castMap(raw)),
    ],
    targetedIds: [
      for (final id in (json['targetedIds'] as List<Object?>?) ?? const [])
        id! as String,
    ],
    sequence: json['sequence']! as int,
    winner: json['winner'] == null
        ? null
        : PlayerSeat.fromName(json['winner']! as String),
    endReason: json['endReason'] == null
        ? null
        : EndReason.fromName(json['endReason']! as String),
    log: [
      for (final raw in (json['log'] as List<Object?>?) ?? const [])
        GameLogEntry.fromJson(_castMap(raw)),
    ],
  );

  @override
  final Set<PlayerSeat> handsTrashed;
  @override
  final Set<TurnMemory> remembered;

  /// Who takes the turn after this one, if an effect says so.
  final PlayerSeat? nextTurnOf;

  /// Match identifier.
  final String matchId;

  /// 1-based match turn counter.
  @override
  final int turnNumber;

  /// Seat that goes first.
  final PlayerSeat firstPlayer;

  /// Seat whose turn is currently active.
  @override
  final PlayerSeat activePlayer;

  /// Current lifecycle/turn phase.
  final TurnPhase phase;

  /// ID of the phase in [GameRules.turn], or `null` before the first turn and
  /// in what older versions sent or stored. See [turnPhase].
  final String? turnPhaseId;

  /// Perspective this projection was built for.
  final ViewerRole viewer;

  /// Projected board for Player 1.
  final ProjectedPlayerBoard p1;

  /// Projected board for Player 2.
  final ProjectedPlayerBoard p2;

  /// Active combat state, if a battle is underway.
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

  /// Projected interactive prompt (redacted when containing hidden info for
  /// another seat).
  final ProjectedPrompt? pendingPrompt;

  /// Public-only view of queued triggered abilities.
  final List<ProjectedPendingTrigger> pendingTriggers;

  /// The cards in play that an effect has hit, until it is done with them. See
  /// [targetedCards]. Older servers do not send them.
  final List<String> targetedIds;

  /// Monotonic action sequence counter.
  final int sequence;

  /// Winning seat when [phase] is [TurnPhase.gameOver].
  final PlayerSeat? winner;

  /// Reason the match ended when [phase] is [TurnPhase.gameOver].
  final EndReason? endReason;

  /// Public combat and action log.
  final List<GameLogEntry> log;

  /// Whether this match has ended.
  bool get isGameOver => phase == .gameOver;

  /// What it would be like if [seat] gave [amount] active Energy to its card
  /// [instanceId], before any effect that this sets off. Only to show it: the
  /// match itself is changed by the engine.
  ProjectedGameState ifGiven(PlayerSeat seat, String instanceId, int amount) =>
      ProjectedGameState(
        matchId: matchId,
        turnNumber: turnNumber,
        firstPlayer: firstPlayer,
        activePlayer: activePlayer,
        phase: phase,
        viewer: viewer,
        p1: seat == .p1 ? p1._giving(instanceId, amount) : p1,
        p2: seat == .p2 ? p2._giving(instanceId, amount) : p2,
        sequence: sequence,
        turnPhaseId: turnPhaseId,
        battle: battle,
        powerModifiers: powerModifiers,
        costModifiers: costModifiers,
        keywordModifiers: keywordModifiers,
        restrictions: restrictions,
        handsTrashed: handsTrashed,
        remembered: remembered,
        nextTurnOf: nextTurnOf,
        pendingPrompt: pendingPrompt,
        pendingTriggers: pendingTriggers,
        targetedIds: targetedIds,
        winner: winner,
        endReason: endReason,
        log: log,
      );

  /// What somebody sees who looks over the shoulder of this viewer: the same
  /// cards, but no choice that only the viewer has. They know the match as
  /// [matchId], because the ID of a match on a device can tell its seed, and
  /// with that everything that is hidden.
  ProjectedGameState overTheShoulder({required String matchId}) =>
      ProjectedGameState(
        matchId: matchId,
        turnNumber: turnNumber,
        firstPlayer: firstPlayer,
        activePlayer: activePlayer,
        phase: phase,
        viewer: .spectator,
        p1: p1,
        p2: p2,
        sequence: sequence,
        turnPhaseId: turnPhaseId,
        battle: battle,
        powerModifiers: powerModifiers,
        costModifiers: costModifiers,
        keywordModifiers: keywordModifiers,
        restrictions: restrictions,
        handsTrashed: handsTrashed,
        remembered: remembered,
        nextTurnOf: nextTurnOf,
        pendingPrompt: switch (pendingPrompt) {
          VisiblePrompt(:final prompt) => _projectPrompt(prompt, .spectator),
          final other => other,
        },
        pendingTriggers: pendingTriggers,
        targetedIds: targetedIds,
        winner: winner,
        endReason: endReason,
        log: log,
      );

  /// The phase in [rules] that the turn is in, or `null` if that is unknown.
  RulesPhase? turnPhase(GameRules rules) =>
      rules.turn.phases[turnPhaseId] ??
      (phase == .main
          ? rules.turn.phases.values
                .where((phase) => phase.actions.isNotEmpty)
                .firstOrNull
          : null);

  /// Returns the projected board owned by [seat].
  @override
  ProjectedPlayerBoard boardOf(PlayerSeat seat) => seat == .p1 ? p1 : p2;

  /// The numbers of the cards in here that [catalog] does not have, as when a
  /// server has other cards. The sources of waiting triggers don't count.
  Set<String> unknownCards(CardCatalog catalog) =>
      _unknownCards(toJson(), catalog).toSet();

  /// Encodes this projected state to JSON (never includes `rngState`).
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'turnNumber': turnNumber,
    'firstPlayer': firstPlayer.name,
    'activePlayer': activePlayer.name,
    'phase': phase.name,
    if (turnPhaseId != null) 'turnPhase': turnPhaseId,
    'viewer': viewer.name,
    'p1': p1.toJson(),
    'p2': p2.toJson(),
    if (battle != null) 'battle': battle!.toJson(),
    'powerModifiers': [for (final m in powerModifiers) m.toJson()],
    'costModifiers': [for (final m in costModifiers) m.toJson()],
    if (keywordModifiers.isNotEmpty)
      'keywordModifiers': [for (final m in keywordModifiers) m.toJson()],
    if (restrictions.isNotEmpty)
      'restrictions': [for (final r in restrictions) r.toJson()],
    if (handsTrashed.isNotEmpty)
      'handsTrashed': [for (final seat in handsTrashed) seat.name],
    if (remembered.isNotEmpty)
      'remembered': [for (final m in remembered) turnMemoryToJson(m)],
    if (nextTurnOf != null) 'nextTurnOf': nextTurnOf!.name,
    if (pendingPrompt != null) 'pendingPrompt': pendingPrompt!.toJson(),
    if (pendingTriggers.isNotEmpty)
      'pendingTriggers': [for (final t in pendingTriggers) t.toJson()],
    if (targetedIds.isNotEmpty) 'targetedIds': targetedIds,
    'sequence': sequence,
    if (winner != null) 'winner': winner!.name,
    if (endReason != null) 'endReason': endReason!.name,
    'log': [for (final entry in log) entry.toJson()],
  };
}

Iterable<String> _unknownCards(Object? json, CardCatalog catalog) sync* {
  switch (json) {
    case final Map<String, Object?> map:
      for (final MapEntry(:key, :value) in map.entries) {
        if (key == 'cardId' && value is String) {
          if (catalog[value] == null) yield value;
          // These name a card by its place in the match ([TurnMemory]).
        } else if (key != 'remembered') {
          yield* _unknownCards(value, catalog);
        }
      }
    case final List<Object?> list:
      for (final value in list) {
        yield* _unknownCards(value, catalog);
      }
  }
}

/// Projects authoritative [state] into a wire-safe [ProjectedGameState] for
/// [viewer].
///
/// With [openHands], the viewer sees both hands, and what the log says about
/// them. Only for a match in which nobody has anything to hide, as when bots
/// play: a server never sends this.
ProjectedGameState projectGameState(
  GameState state,
  ViewerRole viewer, {
  bool openHands = false,
}) => ProjectedGameState(
  matchId: state.matchId,
  turnNumber: state.turnNumber,
  firstPlayer: state.firstPlayer,
  activePlayer: state.activePlayer,
  phase: state.phase,
  turnPhaseId: state.turnPoint?.id,
  viewer: viewer,
  p1: _projectBoard(state, .p1, openHands ? .p1 : viewer),
  p2: _projectBoard(state, .p2, openHands ? .p2 : viewer),
  battle: state.battle?.projected,
  powerModifiers: state.powerModifiers,
  costModifiers: state.costModifiers,
  keywordModifiers: state.keywordModifiers,
  restrictions: state.restrictions,
  handsTrashed: state.handsTrashed,
  remembered: state.remembered,
  nextTurnOf: state.nextTurnOf,
  pendingPrompt: _projectPrompt(state.pendingPrompt, viewer),
  pendingTriggers: _projectPendingTriggers(state),
  targetedIds: targetedCards(state),
  sequence: state.sequence,
  winner: state.winner,
  endReason: state.endReason,
  log: [
    for (final entry in state.log)
      ?entry.seenBy(openHands ? entry.hiddenFor : viewer.seat),
  ],
);

List<ProjectedPendingTrigger> _projectPendingTriggers(GameState state) {
  if (state.pendingTriggers.isEmpty) {
    return const [];
  }
  final publicIds = <String>{};
  for (final board in [state.p1, state.p2]) {
    publicIds.add(board.leader.instanceId);
    for (final c in board.characters) {
      publicIds.add(c.instanceId);
    }
    if (board.stage != null) {
      publicIds.add(board.stage!.instanceId);
    }
    for (final c in board.trash) {
      publicIds.add(c.instanceId);
    }
    for (final c in board.life) {
      if (c.faceUp) {
        publicIds.add(c.instanceId);
      }
    }
  }
  return [
    for (final t in state.pendingTriggers)
      if (publicIds.contains(t.sourceInstanceId))
        ProjectedPendingTrigger(
          controller: t.controller,
          abilityId: t.abilityId,
          trigger: t.trigger,
          sourceInstanceId: t.sourceInstanceId,
          sourceCardId: t.sourceCardId,
        )
      else
        ProjectedPendingTrigger(
          controller: t.controller,
          abilityId: 'hidden',
          trigger: t.trigger,
        ),
  ];
}

/// The Characters whose player still has to choose a spot. If a question before
/// that is about one of them, it has to be seen.
Set<String> _unplacedIn(GameState state) {
  final prompt = state.pendingPrompt;
  final isAsked = asksForSpot(prompt);
  // After the end, nobody is asked any more.
  if (state.isGameOver || state.unplaced.isEmpty && !isAsked) return const {};
  return {
    ...state.unplaced,
    if (prompt case ChooseOptionPrompt(:final targetId?, spots: _?)) targetId,
  }.difference({
    if (!isAsked)
      ...switch (prompt) {
        SelectTargetsPrompt(:final candidateInstanceIds) =>
          candidateInstanceIds,
        ChooseOptionPrompt(:final targetId, :final sourceInstanceId) => [
          targetId ?? sourceInstanceId,
        ],
        ConfirmAbilityPrompt(:final all) => [
          for (final trigger in all) trigger.sourceInstanceId,
        ],
        _ => const <String>[],
      },
  });
}

ProjectedPlayerBoard _projectBoard(
  GameState state,
  PlayerSeat seat,
  ViewerRole viewer,
) {
  final board = state.boardOf(seat);
  final unplaced = _unplacedIn(state);
  return ProjectedPlayerBoard(
    seat: board.seat,
    leader: board.leader,
    characters: board.characters,
    characterSpots: board.characterSpots,
    unplaced: [
      for (final card in board.characters)
        if (unplaced.contains(card.instanceId)) card.instanceId,
    ],
    stage: board.stage,
    activeEnergy: board.activeEnergy,
    restedEnergy: board.restedEnergy,
    energyDeck: board.energyDeck,
    trash: board.trash,
    deckCount: board.deck.length,
    handCount: board.hand.length,
    life: [
      for (var i = 0; i < board.life.length; i++)
        ProjectedLifeSlot(
          instanceId: board.life[i].faceUp
              ? board.life[i].instanceId
              : '${board.seat.name}_life_$i',
          faceUp: board.life[i].faceUp,
          cardId: board.life[i].faceUp ? board.life[i].cardId : null,
        ),
    ],
    visibleHand: viewer.seat == board.seat ? board.hand : null,
  );
}

/// Whether the choice for [effect] tells which cards are in a hand.
bool _choosesFromHand(EffectStep effect) => switch (effect) {
  DrawThenTrashEffect() => true,
  PlayCardEffect(:final chosenId) when chosenId != null => true,
  TargetedEffect(:final target) => target.zones.contains(TargetZone.hand),
  _ => false,
};

ProjectedPrompt? _projectPrompt(PendingPrompt? prompt, ViewerRole viewer) {
  if (prompt == null) {
    return null;
  }
  final viewerSeat = viewer.seat;
  return switch (prompt) {
    ChooseTurnOrderPrompt() || MulliganPrompt() => VisiblePrompt(prompt),
    SelectTargetsPrompt(:final pendingEffect) =>
      prompt.player != viewerSeat && _choosesFromHand(pendingEffect)
          ? WaitingOnOpponentPrompt(player: prompt.player)
          : VisiblePrompt(prompt),
    SelectFromRevealedPrompt() ||
    LifeTriggerPrompt() ||
    ChooseOptionPrompt() ||
    ArrangeCardsPrompt() ||
    ConfirmAbilityPrompt() =>
      prompt.player == viewerSeat
          ? VisiblePrompt(prompt)
          : WaitingOnOpponentPrompt(player: prompt.player),
  };
}

/// Single recorded action within a deterministic [ReplayRecord].
@immutable
class const ReplayActionEntry({
  required final int seq,
  required final PlayerSeat actor,
  required final GameAction action,
}) {
  /// Decodes a [ReplayActionEntry] from JSON.
  factory ReplayActionEntry.fromJson(Map<String, Object?> json) =>
      ReplayActionEntry(
        seq: json['seq']! as int,
        actor: PlayerSeat.fromName(json['actor']! as String),
        action: GameAction.fromJson(_castMap(json['action'])),
      );

  /// Encodes this replay entry to JSON.
  Map<String, Object?> toJson() => {
    'seq': seq,
    'actor': actor.name,
    'action': action.toJson(),
  };
}

/// Deterministic match log storing setup inputs and ordered player actions.
@immutable
class ReplayRecord {
  /// Creates an immutable [ReplayRecord].
  ReplayRecord({
    required this.matchId,
    required this.packVersion,
    required this.seed,
    required this.p1Deck,
    required this.p2Deck,
    required List<ReplayActionEntry> actions,
    this.terms = .standard,
    Iterable<int> checkpoints = const [],
  }) : actions = List.unmodifiable(actions),
       checkpoints = List.unmodifiable(
         {
           for (final step in checkpoints)
             if (step >= 0 && step <= actions.length) step,
         }.toList()..sort(),
       );

  /// Decodes a [ReplayRecord] from JSON.
  factory ReplayRecord.fromJson(Map<String, Object?> json) => ReplayRecord(
    matchId: json['matchId']! as String,
    packVersion: json['packVersion']! as String,
    seed: json['seed']! as int,
    p1Deck: DeckList.fromJson(_castMap(json['p1Deck'])),
    p2Deck: DeckList.fromJson(_castMap(json['p2Deck'])),
    actions: [
      for (final raw in json['actions']! as List<Object?>)
        ReplayActionEntry.fromJson(_castMap(raw)),
    ],
    terms: json['terms'] == null
        ? MatchTerms.fromJson(const {})
        : MatchTerms.fromJson(_castMap(json['terms'])),
    checkpoints: [
      for (final step in json['checkpoints'] as List<Object?>? ?? const [])
        step! as int,
    ],
  );

  /// Match identifier.
  final String matchId;

  /// Card pack version used when this match was played.
  final String packVersion;

  /// Initial PRNG seed passed to [GameEngine.createMatch].
  final int seed;

  /// Deck submitted by Player 1.
  final DeckList p1Deck;

  /// Deck submitted by Player 2.
  final DeckList p2Deck;

  /// What differs from a normal match.
  final MatchTerms terms;

  /// Ordered actions applied during the match.
  final List<ReplayActionEntry> actions;

  /// The moments that the player marked, each as the number of actions before
  /// it, in order. They are private: only the player who set them gets them.
  final List<int> checkpoints;

  /// This replay with other [checkpoints]. Those outside of the match are left
  /// out.
  ReplayRecord withCheckpoints(Iterable<int> checkpoints) => ReplayRecord(
    matchId: matchId,
    packVersion: packVersion,
    seed: seed,
    p1Deck: p1Deck,
    p2Deck: p2Deck,
    actions: actions,
    terms: terms,
    checkpoints: checkpoints,
  );

  /// Who had the first turn, or `null` if nobody chose. Then the seed decided,
  /// or the match ended before.
  PlayerSeat? get firstPlayer => switch (actions.firstOrNull) {
    ReplayActionEntry(
      :final actor,
      action: ChooseTurnOrderAction(:final goFirst),
    ) =>
      goFirst ? actor : actor.opponent,
    _ => null,
  };

  /// Encodes this replay record to JSON.
  Map<String, Object?> toJson() => {
    'matchId': matchId,
    'packVersion': packVersion,
    'seed': seed,
    'p1Deck': p1Deck.toJson(),
    'p2Deck': p2Deck.toJson(),
    'terms': terms.toJson(),
    'actions': [for (final entry in actions) entry.toJson()],
    if (checkpoints.isNotEmpty) 'checkpoints': checkpoints,
  };
}

/// Deterministically recreates the match in [record] and replays its first
/// [stepCount] actions against [catalog].
///
/// Throws a [RangeError] if [stepCount] is outside `0..record.actions.length`.
EngineResult<GameState> replayToStep(
  CardCatalog catalog,
  ReplayRecord record,
  int stepCount,
) {
  RangeError.checkValueInInterval(
    stepCount,
    0,
    record.actions.length,
    'stepCount',
  );

  final engine = GameEngine(catalog);
  final created = engine.createMatch(
    matchId: record.matchId,
    p1Deck: record.p1Deck,
    p2Deck: record.p2Deck,
    seed: record.seed,
    terms: record.terms,
  );
  late GameState state;
  switch (created) {
    case EngineOk(:final value):
      state = value;
    case EngineErr(:final error):
      return EngineErr(error);
  }

  for (var i = 0; i < stepCount; i++) {
    final entry = record.actions[i];
    final next = engine.replayAction(state, entry.actor, entry.action);
    switch (next) {
      case EngineOk(:final value):
        state = value;
      case EngineErr(:final error):
        return EngineErr(error);
    }
  }
  return EngineOk(state);
}

Map<String, Object?> _castMap(Object? value) {
  if (value is Map<String, Object?>) {
    return value;
  }
  if (value is Map) {
    return {
      for (final entry in value.entries) entry.key.toString(): entry.value,
    };
  }
  throw ArgumentError.value(value, 'item', 'Expected JSON object.');
}
