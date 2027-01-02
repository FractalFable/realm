import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_meta/corsair_meta.dart';
import 'package:flutter_test/flutter_test.dart';

import '../fake_pair_player.dart';

void main() {
  final plain = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);
  final green = buildStarterDeck(.green);
  final leaders = [for (final d in plain.starterDecks) d.deck.leaderId];

  CardCatalog withResults({
    List<Object?> simulated = const [],
    List<Object?>? matchups,
  }) => CardCatalog.fromManifest(
    CardPackManifest.fromJson({
      ...plain.manifest.toJson(),
      'starterDecks': [for (final d in plain.starterDecks) d.toJson()],
      'results': {
        'source': 'Counted in a test.',
        'matchups':
            matchups ??
            [
              [leaders[0], leaders[1], 50, 300],
              [leaders[0], leaders[2], 50, 100],
            ],
        'simulated': simulated,
      },
    }),
  );

  late List<FakePairPlayer> players;
  late List<DeckList> saved;
  late String? problem;

  DeckHelperCubit build({CardCatalog? cards, bool fails = false}) {
    players = [];
    saved = [];
    problem = null;
    final cubit = DeckHelperCubit(
      catalog: cards ?? plain,
      saveDeck: (deck) async {
        saved.add(deck);
        return problem;
      },
      newSeed: () => 3,
      effortOf: (_) => const ImproverEffort(
        rounds: 6,
        swapsPerRound: 8,
        pairsPerSwap: 60,
        finalPairs: 200,
      ),
      openPlayer: (catalog) {
        players.add(FakePairPlayer(catalog, fails: fails));
        return players.last;
      },
    );
    addTearDown(cubit.close);
    return cubit;
  }

  test('a rotation takes a Leader away while the app is open', () {
    final cubit = build();
    final format = GameFormat(
      id: 'standard',
      name: 'Standard',
      rotations: [
        FormatRotation(
          from: DateTime.utc(2027, 4),
          baseIds: const {'EX01-001'},
        ),
      ],
    );
    Iterable<String> leaders(DateTime now) =>
        cubit.leadersFor(format.on(now)).map((leader) => leader.id);
    final (march, april) = (DateTime.utc(2027, 3, 31), DateTime.utc(2027, 4));
    expect(leaders(march), contains('EX01-001'));
    expect(leaders(april), isNot(contains('EX01-001')));

    final deck = buildStarterDeck(.red);
    cubit.open(deck, format: format.on(march));
    expect(cubit.state.issues, isEmpty);
    cubit.open(deck, format: format.on(april));
    expect(cubit.state.issues.single.code, DeckIssueCode.rotatedCard);
  });

  test('improves a deck, but keeps the marked cards and the limit', () async {
    final kept = red.mainDeck.first;
    final cubit = build()
      ..open(red)
      ..setKept(kept.cardId, isKept: true)
      ..setReach(.few);
    expect(cubit.state.missingCards, 0);
    await cubit.help();
    final state = cubit.state;
    expect(state.isRunning, isFalse);
    expect(state.hasFailed, isFalse);
    final advice = state.advice!;
    expect(advice.isBetter, isTrue);
    expect(advice.wasFilledUp, isFalse);
    expect(advice.start, red);
    final difference = deckDifference(red, advice.deck);
    expect(difference[kept.cardId], isNull);
    final added = difference.values.where((n) => n > 0).reduce((a, b) => a + b);
    expect(added, inInclusiveRange(1, 6));
    expect(players.single.isClosed, isTrue);
    // The best bot plays, so that a better one gives better advice.
    expect(players.single.played.map((p) => p.difficulty).toSet(), {
      BotDifficulty.planning,
    });
    expect(players.single.played.map((p) => p.effort.guesses).toSet(), {1});
  });

  test('finishes a deck from a few cards, without the unwanted ones', () async {
    final few = red.mainDeck.take(3).toList();
    final idea = DeckList(name: 'Idea', leaderId: red.leaderId, mainDeck: few);
    final cubit = build()..open(idea);
    expect(cubit.state.issues, isEmpty);
    expect(cubit.state.missingCards, 50 - idea.mainDeckCount);
    expect(cubit.state.keep, {for (final entry in few) entry.cardId});

    await cubit.help();
    final first = cubit.state.advice!;
    expect(first.wasFilledUp, isTrue);
    expect(first.hasNewDeck, isTrue);
    expect(validateDeck(first.deck, plain), isEmpty);
    final difference = deckDifference(idea, first.deck);
    expect(difference.values.every((copies) => copies > 0), isTrue);

    final unwanted = difference.keys.first;
    cubit.setAvoided(unwanted, isAvoided: true);
    await cubit.help();
    final second = cubit.state.advice!;
    expect(
      second.deck.mainDeck.map((e) => e.cardId),
      isNot(contains(unwanted)),
    );

    // Whoever gives up a new search still has what the last one found.
    final third = cubit.help();
    cubit.stop();
    await third;
    expect(cubit.state.advice, same(second));
    expect(cubit.state.isRunning, isFalse);
  });

  test('builds a deck for a Leader, chosen or random', () async {
    final cubit = build();
    await cubit.build(leaderId: green.leaderId);
    final chosen = cubit.state;
    expect(chosen.isFromLeader, isTrue);
    expect(chosen.advice!.deck.leaderId, green.leaderId);
    expect(validateDeck(chosen.advice!.deck, plain), isEmpty);
    await cubit.save();
    expect(saved.single.name, plain.require(green.leaderId).nameWithId);

    for (var i = 0; i < 3; i++) {
      final last = cubit.state.deck!.leaderId;
      await cubit.build();
      expect(cubit.state.deck!.leaderId, isNot(last));
      expect(cubit.state.advice!.deck.leaderId, cubit.state.deck!.leaderId);
    }
  });

  test('builds only with owned cards, and says if there are too few', () async {
    final owned = {
      green.leaderId: 1,
      for (final entry in green.mainDeck) entry.cardId: entry.count,
    };
    final cubit = build()
      ..setOwned(owned)
      ..setOwnedOnly(isOwnedOnly: true);
    // The only Leader who is owned.
    await cubit.build();
    expect(cubit.lackingCards, 0);
    expect(cubit.state.deck!.leaderId, green.leaderId);
    expect(deckDifference(cubit.state.advice!.deck, green), isEmpty);

    // Another deck keeps the choice, and the cards that it has.
    cubit.open(red);
    expect(cubit.state.isOwnedOnly, isTrue);
    expect(cubit.lackingCards, 0);
    await cubit.help();
    expect(
      deckDifference(
        red,
        cubit.state.advice!.deck,
      ).entries.where((e) => e.value > 0 && !owned.containsKey(e.key)),
      isEmpty,
    );

    cubit.setOwned({...owned}..remove(green.mainDeck.first.cardId));
    final runs = players.length;
    await cubit.build();
    expect(cubit.state.deck!.leaderId, green.leaderId);
    expect(cubit.lackingCards, green.mainDeck.first.count);
    expect(cubit.state.hasFailed, isFalse);
    expect(players.length, runs);

    // Without any list nobody knows what is owned.
    cubit.setOwned(const {});
    expect(cubit.state.canRun, isFalse);
    cubit.setOwnedOnly(isOwnedOnly: false);
    expect(cubit.state.canRun, isTrue);
    expect(cubit.lackingCards, 0);

    cubit
      ..setOwned(owned)
      ..reset();
    expect(cubit.state.owned, isNull);
  });

  test('what one deck must not have says nothing about a new one', () async {
    final cubit = build()
      ..setOwned({
        for (final leader in leaders) leader: 1,
        for (final entry in green.mainDeck) entry.cardId: entry.count,
      })
      ..setOwnedOnly(isOwnedOnly: true)
      ..open(red)
      ..setAvoided(green.mainDeck.first.cardId, isAvoided: true);
    await cubit.build();
    expect(cubit.state.deck!.leaderId, green.leaderId);
    expect(cubit.lackingCards, 0);
    expect(cubit.state.advice, isNotNull);
  });

  test('a list that changes meanwhile does not disturb a run', () async {
    final cubit = build()
      ..setOwned({for (final entry in red.mainDeck) entry.cardId: 4})
      ..setOwnedOnly(isOwnedOnly: true)
      ..open(red);
    final run = cubit.help();
    cubit
      ..setOwned(const {})
      ..setOwnedOnly(isOwnedOnly: false);
    expect(cubit.state.isRunning, isTrue);
    expect(cubit.state.isOwnedOnly, isTrue);
    await run;
    expect(cubit.state.advice, isNotNull);
    expect(
      deckDifference(red, cubit.state.advice!.deck).keys,
      everyElement(isIn([for (final entry in red.mainDeck) entry.cardId])),
    );
  });

  test('a Leader waits while the helper is busy', () async {
    final cubit = build()..open(red);
    final run = cubit.help();
    await cubit.build(leaderId: green.leaderId);
    expect(cubit.state.deck, same(red));
    expect(cubit.state.next!.deck.leaderId, green.leaderId);
    cubit.stop();
    await run;
  });

  test('a deck with other problems has to be repaired first', () async {
    final wrong = DeckList(
      name: 'Wrong',
      leaderId: red.leaderId,
      mainDeck: const [DeckEntry(cardId: 'EX01-013', count: 9)],
    );
    final cubit = build()..open(wrong);
    expect(cubit.state.issues, isNotEmpty);
    expect(
      cubit.state.issues.map((i) => i.code),
      isNot(contains(DeckIssueCode.wrongMainDeckSize)),
    );
    expect(cubit.state.canRun, isFalse);
    await cubit.help();
    expect(players, isEmpty);
  });

  test('plays popular decks more often, and leaves out misplayed ones', () {
    final cubit = build(
      cards: withResults(
        simulated: [
          [leaders[0], leaders[1], 45, 60],
          [leaders[0], leaders[2], 90, 60],
        ],
      ),
    )..open(green);
    final state = cubit.state;
    expect([
      for (final o in state.opponents) o.meta.deck.leaderId,
    ], leaders.take(3));
    expect([for (final o in state.opponents) o.meta.weight], [400, 300, 100]);
    expect(
      [for (final o in state.opponents) o.isIncluded],
      [true, true, false],
    );
    expect(state.opponents.last.botAdvantage, closeTo(-0.4, 1e-9));

    cubit.setIncluded(state.opponents.last, isIncluded: true);
    expect(cubit.state.included.length, 3);
    for (final opponent in cubit.state.opponents) {
      cubit.setIncluded(opponent, isIncluded: false);
    }
    expect(cubit.state.canRun, isFalse);
  });

  test('without known results, all decks of the cards take part', () {
    final cubit = build()..open(red);
    expect(cubit.state.opponents.length, plain.starterDecks.length);
    expect(cubit.state.included.map((o) => o.meta.weight).toSet(), {1});
  });

  test('the same deck again keeps everything, another one waits', () async {
    final cubit = build()
      ..open(red)
      ..setKept(red.mainDeck.first.cardId, isKept: true);
    final run = cubit.help();
    expect(cubit.state.isRunning, isTrue);
    cubit
      ..open(green)
      ..setKept(red.mainDeck.last.cardId, isKept: true);
    expect(cubit.state.deck, red);
    expect(cubit.state.next!.deck, green);
    expect(cubit.state.keep.length, 1);
    cubit.open(red);
    expect(cubit.state.next, isNull);
    cubit.open(green);
    await run;
    expect(cubit.state.advice, isNotNull);

    cubit.openNext();
    expect(cubit.state.deck, green);
    expect(cubit.state.next, isNull);
    expect(cubit.state.keep, isEmpty);
    expect(cubit.state.advice, isNull);
  });

  test('stopping ends the matches and shows no late result', () async {
    final cubit = build()..open(red);
    final run = cubit.help();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    cubit.stop();
    expect(players.single.isClosed, isTrue);
    await run;
    expect(cubit.state.isRunning, isFalse);
    expect(cubit.state.advice, isNull);
    expect(cubit.state.hasFailed, isFalse);

    // Closing in the middle of a run, as when the cards change.
    final late = build()..open(red);
    final lateRun = late.help();
    await late.close();
    await lateRun;
  });

  test('another account sees nothing of the deck', () async {
    final cubit = build()
      ..setEffort(.normal)
      ..open(red);
    final run = cubit.help();
    cubit.reset();
    await run;
    expect(cubit.state.deck, isNull);
    expect(cubit.state.isRunning, isFalse);
    expect(cubit.state.effort, MetaEffort.normal);
  });

  test('says when a match fails', () async {
    final errors = <Object>[];
    final cubit = build(fails: true)..open(red);
    await cubit.help().catchError(errors.add);
    expect(cubit.state.hasFailed, isTrue);
    expect(cubit.state.isRunning, isFalse);
    expect(players.single.isClosed, isTrue);
  });

  test('saves the new deck once, and again only after a failure', () async {
    final cubit = build()..open(red);
    await cubit.save();
    await cubit.help();
    problem = 'No room.';
    await cubit.save();
    expect(cubit.state.advice!.saving, ImprovementSaving.failed);
    problem = null;
    await cubit.save();
    await cubit.save();
    expect(cubit.state.advice!.saving, ImprovementSaving.done);
    expect(saved.length, 2);
    expect(saved.last.name, '${red.name} (helped)');
    expect(deckDifference(saved.last, cubit.state.advice!.deck), isEmpty);
  });
}
