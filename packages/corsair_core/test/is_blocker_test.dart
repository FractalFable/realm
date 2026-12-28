import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

CardDefinition _card(
  String id, {
  CardType type = .character,
  Set<CardKeyword> keywords = const {},
}) => CardDefinition(
  id: id,
  name: id,
  type: type,
  colors: const {.red},
  cost: type == .leader ? null : 1,
  power: 5000,
  life: type == .leader ? 5 : null,
  keywords: keywords,
);

CardInstance _inPlay(String id) => CardInstance(instanceId: id, cardId: id);

void main() {
  final catalog = CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'blockers',
      name: 'Blockers',
      version: '1',
      cards: [
        _card('LEAD', type: .leader),
        _card('FOE', type: .leader),
        _card('GUARD', keywords: {.blocker}),
        _card('OTHER', keywords: {.blocker}),
        _card('PLAIN'),
        _card('GHOST', keywords: {.evasive}),
      ],
    ),
  );
  final engine = GameEngine(catalog);
  PlayerBoardState board(PlayerSeat seat, String leader, List<String> cards) =>
      PlayerBoardState(
        seat: seat,
        leader: _inPlay(leader),
        characters: [for (final id in cards) _inPlay(id)],
        activeEnergy: 5,
        restedEnergy: 0,
        energyDeck: 5,
        deck: const [],
        hand: const [],
        trash: const [],
        life: const [],
      );
  final state = GameState(
    matchId: 'm',
    rngState: 1,
    sequence: 1,
    turnNumber: 5,
    firstPlayer: .p1,
    activePlayer: .p1,
    phase: .main,
    p1: board(.p1, 'LEAD', ['GHOST']),
    p2: board(.p2, 'FOE', ['GUARD', 'OTHER', 'PLAIN']),
  );

  /// Who can block, and never anyone else than the engine allows.
  Set<String> blockers(GameState state) {
    final found = {
      for (final card in [
        state.p1.leader,
        ...state.p1.characters,
        state.p2.leader,
        ...state.p2.characters,
      ])
        if (state.isBlocker(card, catalog)) card.instanceId,
    };
    if (state.battle?.step == .block) {
      expect(found, {
        for (final action in engine.legalActions(state, .p2))
          if (action is DeclareBlockerAction) ?action.blockerInstanceId,
      });
    }
    return found;
  }

  GameState with1(KeywordModifier modifier) =>
      state.copyWith(keywordModifiers: [modifier]);
  KeywordModifier gives(String id, CardKeyword keyword) => KeywordModifier(
    targetInstanceId: id,
    keyword: keyword,
    duration: .thisTurn,
    sourceSeat: .p1,
  );
  GameState attacked({
    String by = 'LEAD',
    String on = 'FOE',
    BattleStep step = .block,
  }) => state.copyWith(
    battle: ActiveBattle(
      attackerSeat: .p1,
      attackerInstanceId: by,
      defenderSeat: .p2,
      targetInstanceId: on,
      step: step,
    ),
  );

  test('follows what a card has now, not what is printed', () {
    expect(blockers(state), {'GUARD', 'OTHER'});
    expect(blockers(with1(gives('PLAIN', .blocker))), {
      'GUARD',
      'OTHER',
      'PLAIN',
    });
    expect(blockers(with1(gives('GUARD', .silenced))), {'OTHER'});
    expect(blockers(with1(gives('GUARD', .cannotBlock))), {'OTHER'});
    expect(
      blockers(
        state.copyWith(
          restrictions: [
            const Restriction(
              what: .block,
              duration: .thisTurn,
              sourceSeat: .p1,
              filter: TargetFilter(owner: .opponent, zone: .character),
            ),
          ],
        ),
      ),
      isEmpty,
    );
    final rested = state.withBoard(
      .p2,
      state.p2.copyWith(
        characters: [
          for (final card in state.p2.characters)
            card.copyWith(rested: card.instanceId == 'GUARD'),
        ],
      ),
    );
    expect(blockers(rested), {'OTHER'});
    // A Leader never blocks, whatever it is given.
    expect(blockers(with1(gives('FOE', .blocker))), {'GUARD', 'OTHER'});
  });

  test('follows the attack that is under way', () {
    expect(blockers(attacked()), {'GUARD', 'OTHER'});
    expect(blockers(attacked(on: 'GUARD')), {'OTHER'});
    expect(blockers(attacked(by: 'GHOST')), isEmpty);
    // After that step, they are there for the next attack.
    expect(blockers(attacked(by: 'GHOST', on: 'GUARD', step: .counter)), {
      'GUARD',
      'OTHER',
    });
  });

  test('is the same for what a player sees', () {
    final view = projectGameState(attacked(on: 'GUARD'), .p1);
    expect(
      [
        for (final card in view.p2.characters)
          if (view.isBlocker(card, catalog)) card.instanceId,
      ],
      ['OTHER'],
    );
  });
}
