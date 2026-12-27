import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  test('a player sees the same numbers as the server during a match', () {
    final catalog = buildStarterCatalog();
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog);
    var state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.green),
          seed: 7,
        )
        .valueOrNull!;
    var checked = 0;
    for (var step = 0; step < 150 && !state.isGameOver; step++) {
      final seat =
          state.pendingPrompt?.player ??
          state.battle?.defenderSeat ??
          state.activePlayer;
      state = engine
          .applyAction(state, seat, bot.chooseAction(state, seat))
          .valueOrNull!;
      for (final role in ViewerRole.values) {
        final seen = ProjectedGameState.fromJson(
          projectGameState(state, role).toJson(),
        );
        for (final owner in PlayerSeat.values) {
          for (final card in state.cardsInPlay(owner)) {
            checked++;
            final (seenOwner, seenCard) = seen.findInPlay(card.instanceId)!;
            expect(seenOwner, owner);
            expect(
              seen.effectivePower(owner, seenCard, catalog),
              state.effectivePower(owner, card, catalog),
            );
            expect(
              seen.effectiveCost(seenCard, catalog),
              state.effectiveCost(card, catalog),
            );
            for (final ability
                in catalog.require(card.cardId).abilitiesFor(.activateMain)) {
              expect(
                engine.canActivate(seen, owner, seenCard, ability),
                engine.canActivate(state, owner, card, ability),
              );
            }
          }
        }
      }
    }
    expect(checked, greaterThan(500));
  });

  test('hidden cards never match a filter', () {
    final catalog = buildStarterCatalog();
    final engine = GameEngine(catalog);
    var state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildStarterDeck(.green),
          seed: 7,
        )
        .valueOrNull!;
    state = engine
        .applyAction(
          state,
          state.pendingPrompt!.player,
          const ChooseTurnOrderAction(goFirst: true),
        )
        .valueOrNull!;
    List<String> hand(MatchView view, TargetOwner owner) => view.findTargets(
      .p1,
      TargetFilter(owner: owner, zone: .hand),
      catalog,
      sourceInstanceId: '',
    );
    final seen = projectGameState(state, .p1);
    expect(hand(seen, .self), hasLength(GameRules.builtIn.openingHand));
    expect(hand(seen, .opponent), isEmpty);
    expect(hand(state, .opponent), hasLength(GameRules.builtIn.openingHand));
  });

  test('the bot readies the card that an effect lets attack at once', () {
    CardInstance card(String id, String cardId) => CardInstance(
      instanceId: id,
      cardId: cardId,
      rested: true,
      turnPlayed: 5,
    );
    CardDefinition character(String id, int power) => CardDefinition(
      id: id,
      name: id,
      type: .character,
      colors: const {.red},
      cost: 3,
      power: power,
    );
    final catalog = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'test',
        name: 'Test',
        version: '1',
        cards: [
          CardDefinition(
            id: 'LEAD',
            name: 'Lead',
            type: .leader,
            colors: const {.red},
            power: 5000,
            life: 4,
          ),
          character('BIG', 6000),
          character('FAST', 4000),
        ],
      ),
    );
    PlayerBoardState board(PlayerSeat seat, List<CardInstance> characters) =>
        PlayerBoardState(
          seat: seat,
          leader: CardInstance(instanceId: '${seat.name}l', cardId: 'LEAD'),
          characters: characters,
          activeEnergy: 0,
          restedEnergy: 0,
          energyDeck: 10,
          deck: [CardInstance(instanceId: '${seat.name}d', cardId: 'BIG')],
          hand: const [],
          life: [CardInstance(instanceId: '${seat.name}h', cardId: 'BIG')],
          trash: const [],
        );
    GameAction choose({required bool granted}) => SoloBot(catalog).chooseAction(
      GameState(
        matchId: 'm',
        turnNumber: 5,
        firstPlayer: .p1,
        activePlayer: .p1,
        phase: .main,
        p1: board(.p1, [card('big', 'BIG'), card('fast', 'FAST')]),
        p2: board(.p2, const []),
        rngState: 1,
        sequence: 1,
        keywordModifiers: [
          if (granted)
            const KeywordModifier(
              targetInstanceId: 'fast',
              keyword: .rush,
              duration: .thisTurn,
              sourceSeat: .p1,
            ),
        ],
        pendingPrompt: SelectTargetsPrompt(
          player: .p1,
          sourceInstanceId: 'p1l',
          abilityId: 'ready',
          candidateInstanceIds: const ['big', 'fast'],
          minTargets: 0,
          maxTargets: 1,
          pendingEffect: const SetActiveEffect(
            target: TargetFilter(owner: .self, zone: .character),
          ),
        ),
      ),
      .p1,
    );
    String target(GameAction action) =>
        (action as SelectTargetsAction).targetInstanceIds.single;
    expect(target(choose(granted: false)), 'big');
    expect(target(choose(granted: true)), 'fast');
  });
}
