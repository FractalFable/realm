import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/src/ui/ability_labels.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CardDefinition character(String id, int cost) => CardDefinition(
    id: id,
    name: id,
    type: .character,
    colors: const {.red},
    cost: cost,
    power: 1000,
  );
  final standard = buildDefaultCorsairCatalog();
  CardCatalog catalogOf(FullBoard fullBoard) => CardCatalog.fromManifest(
    CardPackManifest(
      packId: 'test',
      name: 'Test',
      version: '1',
      cards: [
        ...standard.manifest.cards,
        character('T-LOW', 2),
        character('T-HIGH', 7),
      ],
    ),
    rules: GameRules.fromJson({
      ...standard.rules.toJson(),
      'board': {'characters': 5, 'whenFull': fullBoard.name},
    }),
  );
  final catalog = catalogOf(.replace);

  CardInstance one(String id, String cardId) =>
      CardInstance(instanceId: id, cardId: cardId, turnPlayed: 1);
  final leader = standard.manifest.cards.firstWhere((c) => c.type == .leader);

  PlayerBoardState board(
    PlayerSeat seat, {
    int characters = 0,
    List<String> trash = const [],
    List<String> hand = const [],
  }) => PlayerBoardState(
    seat: seat,
    leader: one('${seat.name}_leader', leader.id),
    characters: [for (var i = 0; i < characters; i++) one('c$i', 'T-LOW')],
    activeEnergy: 5,
    restedEnergy: 0,
    energyDeck: 5,
    deck: const [],
    life: const [],
    hand: [for (final (i, id) in hand.indexed) one('h$i', id)],
    trash: [for (final (i, id) in trash.indexed) one('t$i', id)],
  );

  String? reason(
    EffectStep effect, {
    List<AbilityCost> costs = const [RestSelfCost()],
    List<EffectStep> more = const [],
    int characters = 0,
    List<String> trash = const [],
    List<String> hand = const [],
    CardCatalog? rules,
  }) {
    final state = GameState(
      matchId: 'm',
      turnNumber: 5,
      firstPlayer: .p1,
      activePlayer: .p1,
      phase: .main,
      p1: board(.p1, characters: characters, trash: trash, hand: hand),
      p2: board(.p2),
      rngState: 1,
      sequence: 1,
    );
    return wastedReason(
      CardAbility(
        id: 'a',
        trigger: .activateMain,
        costs: costs,
        effects: [effect, ...more],
      ),
      projectGameState(state, .p1),
      .p1,
      state.p1.leader,
      rules ?? catalog,
    );
  }

  const dig = PlayFromTrashEffect(maxCost: 3);
  final word = catalog.words.trash;

  test('says that nothing in the trash can be played', () {
    final none = 'Would do nothing now: no card in your $word fits.';
    expect(reason(dig), none);
    expect(reason(dig, trash: ['T-HIGH']), none);
    expect(reason(dig, trash: ['T-LOW']), isNull);
    expect(
      reason(dig, costs: const [RestEnergyCost(2)], trash: ['T-HIGH']),
      none,
    );
  });

  test('a full board is a reason only where nobody can make room', () {
    expect(reason(dig, characters: 5, trash: ['T-LOW']), isNull);
    final strict = catalogOf(.refuse);
    expect(
      reason(dig, characters: 5, trash: ['T-LOW'], rules: strict),
      'Would do nothing now: all places are taken.',
    );
    expect(reason(dig, characters: 4, trash: ['T-LOW'], rules: strict), isNull);
  });

  test('looks at the hand of the player, too', () {
    const call = PlayCardEffect(
      target: TargetFilter(
        owner: .self,
        zone: .hand,
        orZone: .trash,
        cardTypes: {.character},
        maxCost: 3,
      ),
    );
    expect(
      reason(call, hand: ['T-HIGH']),
      'Would do nothing now: no card in your hand or $word fits.',
    );
    expect(reason(call, hand: ['T-LOW']), isNull);
  });

  test('says nothing where it is not certain', () {
    // What is paid may be what is played.
    expect(reason(dig, costs: const [TrashFromHandCost(1)]), isNull);
    expect(reason(dig, more: const [DrawCardsEffect(1)]), isNull);
    expect(
      reason(
        const PlayCardEffect(
          target: TargetFilter(owner: .self, zone: .deckTop),
        ),
      ),
      isNull,
    );
  });
}
