import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

/// What a filter needs at least, and [more].
Map<String, Object?> at(
  String zone, [
  String owner = 'self',
  Map<String, Object?> more = const {},
]) => {'owner': owner, 'zone': zone, ...more};

final Map<String, Object?> itself = at('character', 'self', {'onlySelf': true});

const drawOne = [
  {'kind': 'draw', 'count': 1},
];

/// A red Character called [id] with 5000 power and a cost of 3, and [more]. Its
/// ability `a` does [effects] when its player likes, unless [ability] says
/// something else.
Map<String, Object?> card(
  String id, {
  List<Map<String, Object?>>? effects,
  Map<String, Object?> ability = const {},
  Map<String, Object?> more = const {},
}) => {
  'id': id,
  'name': id,
  'type': 'character',
  'colors': ['red'],
  'cost': 3,
  'power': 5000,
  if (effects != null)
    'abilities': [
      {
        'id': 'a',
        'trigger': 'activateMain',
        if (!ability.containsKey('trigger')) 'oncePerTurn': true,
        'effects': effects,
        ...ability,
      },
    ],
  ...more,
};

/// A game with a few invented cards, and matches in the middle of a turn.
///
/// There are always a Leader `LEAD` and a Character `PLAIN`.
class SmallMatch {
  SmallMatch(List<Map<String, Object?>> cards, {Map<String, Object?>? rules})
    : catalog = CardCatalog.fromManifest(
        CardPackManifest.parse(
          jsonEncode({
            'packId': 'test',
            'name': 'Test',
            'version': '1',
            if (rules != null) ...{
              // With rules of its own, a pack needs a deck of its own.
              'rules': {
                ...rules,
                'deck': {
                  ...rules['deck']! as Map<String, Object?>,
                  'copies': 50,
                },
              },
              'starterDecks': [
                {
                  'id': 'plain',
                  'name': 'Plain',
                  'leaderId': 'LEAD',
                  'mainDeck': [
                    {'cardId': 'PLAIN', 'count': 50},
                  ],
                },
              ],
            },
            'cards': [
              card('LEAD', more: {'type': 'leader', 'life': 4, 'cost': null}),
              card('PLAIN'),
              ...cards,
            ],
          }),
        ),
      );

  final CardCatalog catalog;
  late final engine = GameEngine(catalog);

  /// [mine] are in play for the first player, whose turn it is, and [theirs]
  /// for the other one. A card has its own name in small letters as ID, with
  /// `h_`, `t_`, or `l_` before it in a hand, the trash, or Life. The second one
  /// of the same has a 2 at the end.
  ///
  /// Each player has 3 active and 2 rested Energy.
  GameState state({
    List<String> mine = const [],
    List<String> theirs = const [],
    List<String> hand = const [],
    List<String> theirHand = const [],
    List<String> trash = const [],
    List<String>? life,
    List<String>? theirLife,
    String leader = 'LEAD',
    String theirLeader = 'LEAD',
  }) {
    final seen = <String, int>{};
    CardInstance at(String id, [String before = '']) {
      final name = '$before${id.toLowerCase()}';
      final count = seen[name] = (seen[name] ?? 0) + 1;
      return CardInstance(
        instanceId: count == 1 ? name : '$name$count',
        cardId: id,
        turnPlayed: before.isEmpty ? 1 : 0,
      );
    }

    PlayerBoardState board(PlayerSeat seat) {
      final isFirst = seat == .p1;
      return PlayerBoardState(
        seat: seat,
        leader: CardInstance(
          instanceId: '${seat.name}_leader',
          cardId: isFirst ? leader : theirLeader,
        ),
        characters: [for (final id in isFirst ? mine : theirs) at(id)],
        hand: [for (final id in isFirst ? hand : theirHand) at(id, 'h_')],
        activeEnergy: 3,
        restedEnergy: 2,
        energyDeck: 5,
        deck: [
          for (var i = 0; i < 20; i++)
            CardInstance(instanceId: '${seat.name}_d$i', cardId: 'PLAIN'),
        ],
        life: [
          if (isFirst ? life : theirLife case final ids?)
            for (final id in ids) at(id, 'l_')
          else
            for (var i = 0; i < 4; i++)
              CardInstance(instanceId: '${seat.name}_l$i', cardId: 'PLAIN'),
        ],
        trash: [
          if (isFirst)
            for (final id in trash) at(id, 't_'),
        ],
      );
    }

    return GameState(
      matchId: 'm',
      turnNumber: 5,
      firstPlayer: .p1,
      activePlayer: .p1,
      phase: .main,
      p1: board(.p1),
      p2: board(.p2),
      rngState: 1,
      sequence: 1,
    );
  }

  /// [state] in which the card [id] in play is changed by [change].
  GameState changed(
    GameState state,
    String id,
    CardInstance Function(CardInstance card) change,
  ) => PlayerSeat.values.fold(state, (next, seat) {
    final board = next.boardOf(seat);
    CardInstance same(CardInstance c) => c.instanceId == id ? change(c) : c;
    return next.withBoard(
      seat,
      board.copyWith(
        leader: same(board.leader),
        characters: board.characters.map(same).toList(),
      ),
    );
  });

  GameState rested(GameState state, String id) =>
      changed(state, id, (c) => c.copyWith(rested: true));

  /// Takes [action] for the player who has to answer or act now.
  GameState act(GameState state, GameAction action) {
    final battle = state.battle;
    final seat =
        state.pendingPrompt?.player ??
        battle?.defenderSeat ??
        state.activePlayer;
    final result = engine.applyAction(state, seat, action);
    expect(result.errorOrNull, isNull, reason: '$action');
    return result.valueOrNull!;
  }

  GameState use(GameState state, String id) =>
      act(state, ActivateAbilityAction(sourceInstanceId: id, abilityId: 'a'));

  GameState play(GameState state, String id) =>
      act(state, PlayCardAction(handInstanceId: 'h_$id'));

  GameState choose(GameState state, List<String> ids) =>
      act(state, SelectTargetsAction(targetInstanceIds: ids));

  GameState option(GameState state, int index) =>
      act(state, ChooseOptionAction(index));

  GameState answer(GameState state, {required bool yes}) =>
      act(state, ConfirmAbilityAction(use: yes));

  GameState attack(GameState state, String attacker, String target) => act(
    state,
    DeclareAttackAction(attackerInstanceId: attacker, targetInstanceId: target),
  );

  /// Lets the attack go on without a block or a counter.
  GameState letThrough(GameState state) {
    var next = state;
    while (next.battle != null && next.pendingPrompt == null) {
      next = act(
        next,
        next.battle!.step == .block
            ? const DeclareBlockerAction()
            : const PassCounterStepAction(),
      );
    }
    return next;
  }

  GameState endTurn(GameState state) => act(state, const EndMainPhaseAction());

  bool canUse(GameState state, String id) => engine
      .legalActions(state, state.activePlayer)
      .any((a) => a is ActivateAbilityAction && a.sourceInstanceId == id);

  int power(GameState state, String id) {
    final (owner, card) = state.findInPlay(id)!;
    return state.effectivePower(owner, card, catalog);
  }

  /// What the player may choose from now.
  List<String> choices(GameState state) => switch (state.pendingPrompt) {
    final SelectTargetsPrompt prompt => prompt.candidateInstanceIds,
    final other => fail('$other is no choice of cards'),
  };
}

List<String> idsOf(List<CardInstance> cards) => [
  for (final card in cards) card.instanceId,
];
