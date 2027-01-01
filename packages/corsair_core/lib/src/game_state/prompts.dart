part of '../game_state.dart';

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

  /// What is left of the effect that has played it. Clients do not get it.
  final PendingTrigger? then,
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

/// Player inspects cards of their deck and picks up to [picksLeft] of them. What
/// happens with those and with the others is up to the [search].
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
    this.takesSeveral = true,
    this.differentNames = false,
    this.room,
    bool? toLife,
    this.search,
    List<EffectStep> remainingEffects = const [],
  }) : toLife =
           toLife ?? (search != null && !search.play && search.to == .lifeTop),
       revealedCards = List.unmodifiable(revealedCards),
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

  /// How many cards the player may still take.
  final int picksLeft;

  /// Whether a `SelectRevealedCardsAction` can take all of them at once. An
  /// older server only takes one after the other.
  final bool takesSeveral;

  /// Whether no two of the cards can have the same name.
  final bool differentNames;

  /// How many more Characters there is room for, if they come into play and do
  /// not replace others.
  final int? room;

  /// Whether the cards go on top of Life, the first one above the others.
  final bool toLife;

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
    if (picksLeft != 1) ...{
      'picksLeft': picksLeft,
      if (takesSeveral) 'takesSeveral': true,
      if (differentNames) 'differentNames': true,
      'room': ?room,
    },
    if (toLife) 'toLife': true,
  };

  /// How many cards the player can take together. That can be fewer than
  /// [picksLeft].
  int mostTogether(CardCatalog catalog) {
    if (picksLeft < 2 || (room == null && !differentNames)) {
      return math.min(picksLeft, eligibleInstanceIds.length);
    }
    var most = 0;
    // One card can have several names, so it matters which one comes first.
    for (final first in eligibleInstanceIds) {
      final taken = [first];
      for (final id in eligibleInstanceIds) {
        if (taken.length < picksLeft &&
            !taken.contains(id) &&
            fitTogether([...taken, id], catalog)) {
          taken.add(id);
        }
      }
      most = math.max(most, taken.length);
      if (most == picksLeft) break;
    }
    return most;
  }

  /// Whether the player can take the cards [ids] together.
  bool fitTogether(List<String> ids, CardCatalog catalog) {
    final cards = [
      for (final card in revealedCards)
        if (ids.contains(card.instanceId)) catalog.of(card),
    ];
    final names = <String>{};
    return (room == null ||
            cards.where((card) => card.type == .character).length <= room!) &&
        (!differentNames ||
            cards.every((card) {
              final isNew = !card.names.any(names.contains);
              names.addAll(card.names);
              return isNew;
            }));
  }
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
