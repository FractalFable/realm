import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final full = buildStarterDeck(.red);
  final small = DeckList(
    name: 'Small',
    leaderId: 'EX01-001',
    mainDeck: const [
      DeckEntry(cardId: 'EX01-003', count: 14),
      DeckEntry(cardId: 'EX01-030', count: 10),
    ],
  );

  GameState start(MatchTerms terms, {DeckList? p1, int seed = 5}) =>
      switch (engine.createMatch(
        matchId: 'm',
        p1Deck: p1 ?? full,
        p2Deck: full,
        seed: seed,
        terms: terms,
      )) {
        EngineOk(:final value) => value,
        EngineErr(:final error) => throw StateError(error.message),
      };

  GameState act(GameState state, GameAction action) => (engine.applyAction(
    state,
    state.pendingPrompt!.player,
    action,
  ) as EngineOk<GameState>).value;

  test('a small deck with any copies and colors needs free decks', () {
    expect(() => start(.standard, p1: small), throwsStateError);
    final state = start(const MatchTerms(freeDecks: true), p1: small);
    expect(state.p1.deck, hasLength(24));
  });

  test('a free deck still has to be a deck', () {
    List<DeckIssueCode> issues(String leaderId, List<DeckEntry> cards) => [
      for (final issue in validateFreeDeck(
        DeckList(name: 'x', leaderId: leaderId, mainDeck: cards),
        catalog,
      ))
        issue.code,
    ];
    const plenty = DeckEntry(cardId: 'EX01-003', count: 30);
    expect(issues('EX01-001', const [plenty]), isEmpty);
    expect(issues('NOPE-001', const [plenty]), [DeckIssueCode.unknownCard]);
    expect(issues('EX01-003', const [plenty]), [
      DeckIssueCode.invalidLeaderType,
    ]);
    expect(
      issues('EX01-001', const [
        plenty,
        DeckEntry(cardId: 'EX01-015', count: 1),
      ]),
      [DeckIssueCode.leaderInMainDeck],
    );
    expect(
      issues('EX01-001', const [DeckEntry(cardId: 'EX01-003', count: 19)]),
      [DeckIssueCode.wrongMainDeckSize],
    );
  });

  test('a head start gives cards and Energy, and a mulligan keeps it', () {
    var state = start(
      const MatchTerms(p2: SeatTerms(extraCards: 2, extraEnergy: 3)),
    );
    expect(state.p2.activeEnergy, 3);
    expect(state.p2.totalEnergy, 10);
    state = act(state, const ChooseTurnOrderAction(goFirst: true));
    expect(state.p1.hand, hasLength(5));
    expect(state.p2.hand, hasLength(7));

    state = act(state, const MulliganAction(keepHand: false));
    state = act(state, const MulliganAction(keepHand: false));
    // Whoever goes first draws nothing in the first turn.
    expect(state.p1.hand, hasLength(5));
    expect(state.p2.hand, hasLength(7));
    final ids = [
      for (final card in [...state.p2.hand, ...state.p2.deck, ...state.p2.life])
        card.instanceId,
    ];
    expect(ids.toSet(), hasLength(50));
    final energy = state.p2.activeEnergy;
    expect(energy, state.activePlayer == .p2 ? 4 : 3);
  });

  test('a head start that does not fit is refused, not thrown', () {
    for (final seat in const [
      SeatTerms(extraCards: 45),
      SeatTerms(extraCards: -1),
      SeatTerms(extraEnergy: 11),
      SeatTerms(extraEnergy: -1),
    ]) {
      expect(() => start(MatchTerms(p1: seat)), throwsStateError);
    }
  });

  test('bots finish matches with small decks, and a replay is the same', () {
    const terms = MatchTerms(
      freeDecks: true,
      p1: SeatTerms(extraCards: 1),
      p2: SeatTerms(extraEnergy: 1),
    );
    for (var seed = 1; seed <= 10; seed++) {
      final match = simulateMatch(
        catalog,
        first: small,
        second: full,
        seed: seed,
        secondDifficulty: .novice,
        terms: terms,
      );
      expect(match.winner, isNotNull);
    }
    final record = ReplayRecord(
      matchId: 'm',
      packVersion: '1',
      seed: 5,
      p1Deck: small,
      p2Deck: full,
      actions: const [],
      terms: terms,
    );
    final read = ReplayRecord.fromJson(record.toJson());
    expect(read.terms, terms);
    final replayed = replayToStep(catalog, read, 0) as EngineOk<GameState>;
    Map<String, Object?> seen(GameState state) =>
        projectGameState(state, .p2).toJson();
    expect(seen(replayed.value), seen(start(terms, p1: small)));
    expect(replayed.value.p2.activeEnergy, 1);
  });

  test('a normal match is stored with the rules that it has', () {
    final record = ReplayRecord(
      matchId: 'm',
      packVersion: '1',
      seed: 5,
      p1Deck: full,
      p2Deck: full,
      actions: const [],
    );
    expect(record.toJson()['terms'], {'oneEnd': true, 'makesRoom': true});
    expect(ReplayRecord.fromJson(record.toJson()).terms, MatchTerms.standard);
  });
}
