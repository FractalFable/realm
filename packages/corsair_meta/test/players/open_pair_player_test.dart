import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_meta/src/players/open_pair_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final pairs = [
    for (var i = 0; i < 8; i++)
      MatchPair(
        deck: buildStarterDeck(.red),
        opponent: buildStarterDeck(.blue),
        seed: simulationSeed(3, i),
        difficulty: .standard,
      ),
  ];

  test('other threads play the matches with the same results', () async {
    final player = openPairPlayer(catalog);
    addTearDown(player.close);

    // None of the matches is played here, so this thread stays free.
    final results = await player.play(pairs).toList();
    expect(
      {for (final (i, record) in results) i: record.toJson()},
      {for (final (i, pair) in pairs.indexed) i: pair.play(catalog).toJson()},
    );
  });

  test('says when a match fails, and goes on with others', () async {
    final player = openPairPlayer(catalog);
    addTearDown(player.close);
    final broken = MatchPair(
      deck: DeckList(
        name: 'Broken',
        leaderId: 'EX01-999',
        mainDeck: pairs.first.deck.mainDeck,
      ),
      opponent: pairs.first.opponent,
      seed: 1,
    );

    await expectLater(player.play([broken]).toList(), throwsStateError);
    expect(await player.play([pairs.first]).toList(), hasLength(1));
  });

  test('ends in the middle when it is closed', () async {
    final player = openPairPlayer(catalog);
    final result = player.play(pairs).toList();
    player.close();
    await expectLater(result, throwsA(isA<PairPlayerClosed>()));
  });
}
