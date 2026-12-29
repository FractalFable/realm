import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final (red, blue) = (buildStarterDeck(.red), buildStarterDeck(.blue));

  /// As in a voyage, whose fights have cards of their own.
  (CardCatalog, DeckList) upgraded() {
    final better = [
      for (final entry in red.mainDeck)
        upgradedCard(catalog.require(entry.cardId), [
          standardUpgrades.firstWhere((upgrade) => upgrade.id == 'power'),
        ]),
    ];
    return (
      CardCatalog.merge([
        catalog.manifest,
        CardPackManifest(
          packId: 'upgrades',
          name: 'Upgrades',
          version: '1',
          cards: better,
        ),
      ]),
      DeckList(
        name: 'Upgraded',
        leaderId: red.leaderId,
        mainDeck: [
          for (final (i, entry) in red.mainDeck.indexed)
            DeckEntry(cardId: better[i].id, count: entry.count),
        ],
      ),
    );
  }

  void expectSameMoves(
    CardCatalog catalog,
    DeckList deck, {
    MatchTerms terms = .standard,
  }) {
    // As at the table, which writes a log. The other one gets copies.
    final engine = GameEngine(catalog);
    final elsewhere = MatchBot(
      CardCatalog.fromJson(
        (jsonDecode(catalog.jsonPieces.join()) as Map).cast(),
      ),
    );
    var state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: deck,
          p2Deck: blue,
          seed: 6,
          terms: terms,
        )
        .valueOrNull!;
    final actions = <ReplayActionEntry>[];
    const kinds = <PlayerSeat, BotKind>{
      .p1: (difficulty: .planning, style: .aggressive),
      .p2: (difficulty: .planning, style: .balanced),
    };
    while (!state.isGameOver && actions.length < 60) {
      final seat = state.waitsFor!;
      final kind = kinds[seat]!;
      final planned = SoloBot(
        catalog,
        difficulty: kind.difficulty,
        style: kind.style,
      ).decide(state, seat);
      final record = ReplayRecord(
        matchId: 'm',
        packVersion: '1',
        seed: 6,
        p1Deck: deck,
        p2Deck: blue,
        actions: [...actions],
        terms: terms,
      );
      final move = BotMove.fromJson(
        (jsonDecode(
          jsonEncode(
            elsewhere.decideIn(
              ReplayRecord.fromJson(
                (jsonDecode(jsonEncode(record)) as Map).cast(),
              ),
              seat,
              kind,
            ),
          ),
        ) as Map).cast(),
      );
      expect(
        move.action.toJson(),
        planned.action.toJson(),
        reason: 'move ${actions.length}',
      );
      expect(
        move.thoughts?.toJson(),
        BotThoughts.of(catalog, state, planned)?.toJson(),
      );
      state = engine.applyAction(state, seat, planned.action).valueOrNull!;
      actions.add(
        ReplayActionEntry(
          seq: state.sequence,
          actor: seat,
          action: planned.action,
        ),
      );
    }
    expect(actions, hasLength(60));
  }

  test('makes the same moves for the same reasons as a bot at the table', () {
    expectSameMoves(catalog, red);
  });

  test('knows cards with upgrades, and the terms of a fight', () {
    final (cards, deck) = upgraded();
    expect(deck.mainDeck.first.cardId, endsWith('+POWER'));
    expectSameMoves(
      cards,
      deck,
      terms: const MatchTerms(freeDecks: true, p2: SeatTerms(extraCards: 1)),
    );
  });

  group('a catalog in pieces', () {
    void expectWhole(CardCatalog catalog) => expect(
      jsonDecode(catalog.jsonPieces.join()),
      jsonDecode(jsonEncode(catalog)),
    );

    test('is the same as in one', () {
      expectWhole(catalog);
      expectWhole(
        CardCatalog.merge([
          catalog.manifest,
          CardPackManifest(
            packId: 'empty',
            name: 'Empty',
            version: '1',
            cards: const [],
          ),
        ]),
      );
    });

    test('has the network of the bot', () {
      final network = BotNetwork.untrained([
        for (final card in catalog.manifest.cards) card.id,
      ]);
      for (var i = 0; i < network.values.length; i++) {
        network.values[i] = ((i * 7919) % 2003 - 1001) / 977;
      }
      // More than one piece of it.
      expect(network.values.length, greaterThan(30000));
      expectWhole(
        CardCatalog.fromManifest(
          CardPackManifest.fromJson({
            ...catalog.manifest.toJson(),
            'bot': PlanningWeights(network: network).toJson(),
          }),
        ),
      );
    });
  });
}
