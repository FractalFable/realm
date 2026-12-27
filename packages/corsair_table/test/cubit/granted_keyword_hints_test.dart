import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('online play knows keywords that an effect gave to a card', () async {
    final catalog = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'test',
        name: 'Test',
        version: '1',
        cards: [
          CardDefinition(
            id: 'LEAD',
            name: 'Captain',
            type: .leader,
            colors: const {.red},
            power: 5000,
            life: 4,
          ),
          CardDefinition(
            id: 'PLAIN',
            name: 'Deckhand',
            type: .character,
            colors: const {.red},
            cost: 1,
            power: 3000,
          ),
        ],
      ),
    );
    ProjectedPlayerBoard board(PlayerSeat seat, [CardInstance? character]) =>
        ProjectedPlayerBoard(
          seat: seat,
          leader: CardInstance(
            instanceId: '${seat.name}_leader',
            cardId: 'LEAD',
          ),
          characters: [?character],
          activeEnergy: 0,
          restedEnergy: 0,
          energyDeck: 10,
          trash: const [],
          deckCount: 30,
          handCount: 0,
          life: const [],
        );
    ProjectedGameState seen({
      required List<CardKeyword> granted,
      ActiveBattle? battle,
    }) => ProjectedGameState(
      matchId: 'm',
      turnNumber: 5,
      firstPlayer: .p1,
      activePlayer: battle == null ? .p1 : .p2,
      phase: .main,
      viewer: .p1,
      p1: board(
        .p1,
        CardInstance(instanceId: 'new', cardId: 'PLAIN', turnPlayed: 5),
      ),
      p2: board(.p2),
      sequence: 1,
      battle: battle,
      keywordModifiers: [
        for (final keyword in granted)
          KeywordModifier(
            targetInstanceId: 'new',
            keyword: keyword,
            duration: .thisTurn,
            sourceSeat: .p1,
          ),
      ],
    );
    TableLegalHints hints(ProjectedGameState state) =>
        TableLegalHints.fromProjectedState(state, catalog);

    expect(
      hints(seen(granted: const [])).attackTargetsByAttacker,
      isNot(contains('new')),
    );
    expect(
      hints(seen(granted: const [.rush])).attackTargetsByAttacker,
      contains('new'),
    );
    // A card that may not be played is no hint either.
    Set<String> playable(List<Restriction> restrictions) =>
        TableLegalHints.fromProjectedState(
          ProjectedGameState(
            matchId: 'm',
            turnNumber: 5,
            firstPlayer: .p1,
            activePlayer: .p1,
            phase: .main,
            viewer: .p1,
            p1: ProjectedPlayerBoard(
              seat: .p1,
              leader: CardInstance(instanceId: 'p1_leader', cardId: 'LEAD'),
              characters: const [],
              activeEnergy: 5,
              restedEnergy: 0,
              energyDeck: 5,
              trash: const [],
              deckCount: 30,
              handCount: 1,
              visibleHand: [CardInstance(instanceId: 'held', cardId: 'PLAIN')],
              life: const [],
            ),
            p2: board(.p2),
            sequence: 1,
            restrictions: restrictions,
          ),
          catalog,
        ).playableHandIds;
    expect(playable(const []), {'held'});
    expect(
      playable(const [
        Restriction(
          what: .play,
          filter: TargetFilter(owner: .self, zone: .hand),
          duration: .thisTurn,
          sourceSeat: .p1,
        ),
      ]),
      isEmpty,
    );

    const battle = ActiveBattle(
      attackerSeat: .p2,
      attackerInstanceId: 'p2_leader',
      defenderSeat: .p1,
      targetInstanceId: 'p1_leader',
      step: .block,
    );
    expect(hints(seen(granted: const [], battle: battle)).blockerIds, isEmpty);
    expect(hints(seen(granted: const [.blocker], battle: battle)).blockerIds, {
      'new',
    });

    // Tapping such a blocker declares the block.
    final repository = FakeMatchSessionRepository();
    final cubit = TableCubit(catalog: catalog, onlineRepository: repository);
    addTearDown(repository.dispose);
    addTearDown(cubit.close);
    Future<List<MatchClientMessage>> tapDuringBlock(
      List<CardKeyword> granted,
    ) async {
      repository.emit(
        MatchSnapshotMessage(
          state: seen(granted: granted, battle: battle),
          p1Handle: 'Captain',
          p2Handle: 'Rival',
        ),
      );
      await pumpEventQueue();
      await cubit.tapBoardTarget('new');
      return repository.sentMessages;
    }

    await cubit.joinOnlineMatch(matchId: 'm');
    expect(await tapDuringBlock(const []), isEmpty);
    final sent = await tapDuringBlock(const [.blocker]);
    expect(
      (sent.single as SubmitMatchActionMessage).action.toJson(),
      const DeclareBlockerAction(blockerInstanceId: 'new').toJson(),
    );
  });
}
