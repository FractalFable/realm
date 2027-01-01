import 'dart:math' as math;

import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'planning_bot.dart';

/// One of the moves that the bot compared, see [BotThoughts].
@immutable
class const ConsideredMove(
  /// What it is, in words and with hidden cards.
  final String move, {

  /// How likely the bot wins after it, from 0 to 1. For [MoveReason.lethal],
  /// how likely it wins in this turn.
  final double? chance,

  /// What decides between the moves, see [PlannedMove.scores].
  final double? score,
});

/// Why the bot did what it did, for the private log of a match.
///
/// It names the cards in the hand of the bot, so no player may see it during
/// the match.
@immutable
class const BotThoughts({
  required final MoveReason why,

  /// The best moves that it compared. The first is the one it made.
  final List<ConsideredMove> moves = const [],
}) {
  /// Decodes what [toJson] wrote.
  factory BotThoughts.fromJson(Map<String, Object?> json) => BotThoughts(
    why: .values.byName(json['why']! as String),
    moves: [
      for (final move
          in (json['moves'] as List<Object?>? ?? const [])
              .cast<Map<String, Object?>>())
        ConsideredMove(
          move['move']! as String,
          chance: (move['chance'] as num?)?.toDouble(),
          score: (move['score'] as num?)?.toDouble(),
        ),
    ],
  );

  /// What was behind [planned], a decision about [state]. `null` for a bot that
  /// only follows rules, because it has no numbers to show.
  static BotThoughts? of(
    CardCatalog catalog,
    GameState state,
    PlannedMove planned,
  ) => switch (planned.why) {
    .rules => null,
    // The log already says what it did.
    .onlyMove => const BotThoughts(why: .onlyMove),
    final why => BotThoughts(
      why: why,
      moves: [
        for (var i = 0; i < math.min(planned.moves.length, _mostMoves); i++)
          ConsideredMove(
            moveInWords(catalog, state, planned.moves[i]),
            chance: planned.chances.elementAtOrNull(i),
            score: switch (why) {
              .lethal => null,
              .quieter || .style when i == 0 => planned.ownScore,
              _ => planned.scores[i],
            },
          ),
      ],
    ),
  };

  /// More would take the room of older matches, and say little.
  static const _mostMoves = 5;

  /// Encodes this to JSON. Rounds the numbers, because more digits say nothing.
  Map<String, Object?> toJson() {
    double? round(double? value, int digits) =>
        value == null ? null : double.parse(value.toStringAsFixed(digits));
    return {
      'why': why.name,
      if (moves.isNotEmpty)
        'moves': [
          for (final ConsideredMove(:move, :chance, :score) in moves)
            {
              'move': move,
              'chance': ?round(chance, 3),
              'score': ?round(score, 2),
            },
        ],
    };
  }

  /// This in lines, for whoever reads the log.
  List<String> get lines => [
    switch (why) {
      .rules => 'The bot followed its rules.',
      .onlyMove => 'The bot saw only this move.',
      .lethal => 'The bot goes for the win in this turn:',
      .compared => 'The bot compared:',
      .quieter =>
        'The bot compared, and took one that is about as good as the best but '
            'shows less:',
      .style =>
        'The bot compared, and took one that is nearly as good as the best but '
            'fits its style:',
    },
    for (final ConsideredMove(:move, :chance, :score) in moves)
      [
        ' ',
        if (chance != null) '${(chance * 100).toStringAsFixed(1)}%',
        if (score != null) '(${score.toStringAsFixed(2)})',
        move,
      ].join(' '),
  ];
}

/// What [action] does in [state], in a few words and with hidden cards. Each
/// card has its instance in brackets, because there can be several copies.
///
/// With [seenBy], this is for the player there: without instances, and without
/// the names of cards that this player does not see.
String moveInWords(
  CardCatalog catalog,
  GameState state,
  GameAction action, {
  PlayerSeat? seenBy,
}) {
  String card(String id) {
    final shown = switch (state.pendingPrompt) {
      SelectFromRevealedPrompt(:final revealedCards) => revealedCards,
      ArrangeCardsPrompt(:final cards) => cards,
      LifeTriggerPrompt(:final lifeCard) => [lifeCard],
      _ => const <CardInstance>[],
    };
    bool isHidden(CardInstance card) =>
        seenBy != null &&
        !card.faceUp &&
        !shown.any((other) => other.instanceId == card.instanceId) &&
        [
          ...state.boardOf(seenBy.opponent).hand,
          for (final board in [state.p1, state.p2]) ...[
            ...board.life,
            ...board.deck,
          ],
        ].any((other) => other.instanceId == card.instanceId);
    final found = [
      for (final board in [state.p1, state.p2]) ...[
        board.leader,
        ...board.characters,
        ?board.stage,
        ...board.hand,
        ...board.life,
        ...board.trash,
        ...board.deck,
      ],
      ...shown,
    ].where((card) => card.instanceId == id).firstOrNull;
    final name = found == null || isHidden(found)
        ? null
        : catalog.of(found).nameWithId;
    return seenBy != null ? name ?? 'a card' : [?name, '[$id]'].join(' ');
  }

  String cards(Iterable<String> ids) =>
      ids.isEmpty ? 'nothing' : ids.map(card).join(', ');
  final words = catalog.words;
  return switch (action) {
    ChooseTurnOrderAction(:final goFirst) => goFirst ? 'go first' : 'go second',
    MulliganAction(:final keepHand) =>
      keepHand ? 'keep the hand' : 'draw a new hand',
    AttachEnergyAction(:final targetInstanceId, :final amount) =>
      'attach $amount ${words.energy} to ${card(targetInstanceId)}',
    PlayCardAction(:final handInstanceId, :final trashCharacterInstanceId) => [
      'play ${card(handInstanceId)}',
      if (trashCharacterInstanceId != null)
        'in place of ${card(trashCharacterInstanceId)}',
    ].join(' '),
    ActivateAbilityAction(:final sourceInstanceId) when seenBy != null =>
      'use the ability of ${card(sourceInstanceId)}',
    ActivateAbilityAction(:final sourceInstanceId, :final abilityId) =>
      'use $abilityId of ${card(sourceInstanceId)}',
    DeclareAttackAction(:final attackerInstanceId, :final targetInstanceId) =>
      'attack ${card(targetInstanceId)} with ${card(attackerInstanceId)}',
    DeclareBlockerAction(:final blockerInstanceId) =>
      blockerInstanceId == null
          ? 'do not block'
          : 'block with ${card(blockerInstanceId)}',
    PlayCounterCardAction(:final handInstanceId) =>
      'counter with ${card(handInstanceId)}',
    PassCounterStepAction() => 'counter no more',
    ResolveLifeTriggerAction(:final activateTrigger) =>
      activateTrigger ? 'use the trigger' : 'take the card into the hand',
    SelectTargetsAction(:final targetInstanceIds) =>
      'choose ${cards(targetInstanceIds)}',
    SelectRevealedCardAction(:final chosenInstanceId) =>
      'take ${cards([?chosenInstanceId])}',
    SelectRevealedCardsAction(:final chosenInstanceIds) =>
      'take ${cards(chosenInstanceIds)}',
    ConfirmAbilityAction(:final use, :final index, :final all) =>
      switch (state.pendingPrompt) {
        ConfirmAbilityPrompt(others: [_, ...], all: final waiting)
            when !all && (index ?? 0) < waiting.length =>
          '${use ? 'first use' : 'do not use'} the ability of '
              '${card(waiting[index ?? 0].sourceInstanceId)}',
        _ => use ? 'use the ability' : 'do not use the ability',
      },
    ChooseOptionAction(:final index) => switch (state.pendingPrompt) {
      ChooseOptionPrompt(:final labels, :final targetId)
          when index < labels.length =>
        'choose "${labels[index]}"'
            '${targetId == null ? '' : ' for ${cards([targetId])}'}',
      _ => 'choose option ${index + 1}',
    },
    ArrangeCardsAction(:final top, :final bottom) => _arrangedInWords(
      state,
      top: top,
      bottom: bottom,
      cards: cards,
    ),
    EndMainPhaseAction() => 'end the phase',
    ConcedeAction() => 'give up',
  };
}

/// Names only the places that get a card, and none if nothing can change.
String _arrangedInWords(
  GameState state, {
  required List<String> top,
  required List<String> bottom,
  required String Function(Iterable<String> ids) cards,
}) {
  final all = [...top, ...bottom];
  switch (state.pendingPrompt) {
    case ArrangeCardsPrompt(atBottom: true):
      return 'put at the bottom, the last one lowest: ${cards(all)}';
    case ArrangeCardsPrompt(firstToDeck: true):
      final rest = all.skip(1);
      return 'put ${cards(all.take(1))} on top of the deck'
          '${rest.isEmpty ? '' : ', and back from the top: ${cards(rest)}'}';
    // The whole pile: its top and its bottom are only an order.
    case ArrangeCardsPrompt(:final owner, :final life, cards: final before)
        when all.length ==
            (life ? state.boardOf(owner).life : state.boardOf(owner).deck)
                .length:
      final isSame = before.indexed.every((c) => c.$2.instanceId == all[c.$1]);
      if (!isSame) return 'put in order, from the top: ${cards(all)}';
      return 'leave ${cards(all)} where ${all.length == 1 ? 'it is' : 'they are'}';
    default:
      return [
        if (top.isNotEmpty) 'put on top: ${cards(top)}',
        if (bottom.isNotEmpty) 'put at the bottom: ${cards(bottom)}',
      ].join(', and ');
  }
}
