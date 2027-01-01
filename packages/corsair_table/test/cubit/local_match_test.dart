import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_core/testing.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  late MemoryAppStorage storage;
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);

  setUp(() => storage = MemoryAppStorage());

  /// The app after it has opened again on the same device.
  TableCubit open([CardCatalog? cards]) {
    final cubit = TableCubit(
      catalog: cards ?? catalog,
      localMatches: LocalMatchStore(storage),
    );
    addTearDown(cubit.close);
    return cubit;
  }

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  /// Plays [count] actions the way a bot would.
  Future<void> play(TableCubit cubit, int count) async {
    final engine = GameEngine(catalog);
    for (var i = 0; i < count; i++) {
      final record = cubit.localReplayRecord!;
      final state = (replayToStep(
        catalog,
        record,
        record.actions.length,
      ) as EngineOk<GameState>).value;
      if (state.isGameOver) {
        return;
      }
      expect(engine.legalActions(state, .p1), isNotEmpty);
      await cubit.submitAction(SoloBot(catalog).chooseAction(state, .p1));
    }
  }

  test('each match has other cards', () {
    final seeds = {for (var i = 0; i < 50; i++) newMatchSeed()};
    expect(seeds, hasLength(50));
    expect(seeds.every((seed) => seed > 0 && seed <= 0xFFFFFFFF), isTrue);
  });

  test('a match of another mode has a slot and terms of its own', () async {
    const terms = MatchTerms(
      freeDecks: true,
      p2: SeatTerms(extraCards: 2, extraEnergy: 1),
    );
    final small = DeckList(
      name: 'Small',
      leaderId: red.leaderId,
      mainDeck: const [DeckEntry(cardId: 'EX01-003', count: 30)],
    );
    TableCubit openRun() {
      final cubit = TableCubit(
        catalog: catalog,
        localMatches: LocalMatchStore(storage, slot: 'run'),
      );
      addTearDown(cubit.close);
      return cubit;
    }

    await open().startSoloBot(playerDeck: red, seed: 5, playerHandle: 'Normal');
    final run = openRun();
    await run.startSoloBot(
      playerDeck: small,
      seed: 6,
      playerHandle: 'Run',
      terms: terms,
      matchId: 'fight-3',
    );
    await play(run, 6);

    final normal = open();
    expect(await normal.resumeLocalMatch(.soloBot), isTrue);
    expect(table(normal).p1Handle, 'Normal');
    expect(
      normal.localReplayRecord!.terms,
      const MatchTerms(
        choosers: {.p1},
        choosersPlace: true,
        placesAtOnce: true,
        choosersOrder: true,
      ),
      reason: 'The player chooses each target, and the bot does not.',
    );
    final again = openRun();
    expect(await again.resumeLocalMatch(.soloBot, matchId: 'fight-4'), isFalse);
    expect(again.state, isA<TableIdle>());
    expect(await again.resumeLocalMatch(.soloBot, matchId: 'fight-3'), isTrue);
    expect(table(again).p1Handle, 'Run');
    expect(again.localReplayRecord!.toJson(), run.localReplayRecord!.toJson());
    expect(
      again.localReplayRecord!.terms,
      terms.withChoosers(const {.p1}, place: true, order: true),
    );
  });

  test(
    'a bot keeps its style when the match goes on, and in the log',
    () async {
      final logs = MatchLogStore(storage);
      final before = TableCubit(
        catalog: catalog,
        localMatches: LocalMatchStore(storage),
        matchLogs: logs,
      );
      addTearDown(before.close);
      await before.startSoloBot(
        playerDeck: red,
        difficulty: .planning,
        style: .aggressive,
        seed: 5,
      );
      await play(before, 2);
      final log = MatchRecord.fromJson(logs.loadAll().single.toJson());
      expect(log.style, 'aggressive');
      expect(log.withNote('Hm', null).style, 'aggressive');

      final after = open();
      expect(await after.resumeLocalMatch(.soloBot), isTrue);
      expect(after.botDifficulty, BotDifficulty.planning);
      expect(after.botStyle, BotStyle.aggressive);

      await after.startSoloBot(playerDeck: red, seed: 5);
      expect(after.botStyle, BotStyle.balanced);
    },
  );

  test('a solo match goes on where it was, and plays on the same', () async {
    final before = open();
    await before.startSoloBot(
      playerDeck: red,
      botDeck: buildEx02StarterDeck(),
      difficulty: .tactical,
      seed: 5,
      playerHandle: 'Ana',
      botHandle: 'Solo Bot (Tactical)',
    );
    await play(before, 25);
    expect(table(before).projectedState.isGameOver, isFalse);

    final after = open();
    expect(await after.resumeLocalMatch(.soloBot), isTrue);
    expect(after.botDifficulty, BotDifficulty.tactical);
    expect(after.botStyle, BotStyle.balanced);
    expect(table(after).mode, TableMode.soloBot);
    expect(table(after).p1Handle, 'Ana');
    expect(table(after).p2Handle, 'Solo Bot (Tactical)');
    expect(
      table(after).projectedState.toJson(),
      table(before).projectedState.toJson(),
    );

    await play(before, 5);
    await play(after, 5);
    expect(
      after.localReplayRecord!.toJson(),
      before.localReplayRecord!.toJson(),
    );
  });

  test('a goldfish match goes on as one, also from its first prompt', () async {
    await open().startGoldfish(playerDeck: red, seed: 7);
    final after = open();
    expect(await after.resumeLocalMatch(.goldfish), isTrue);
    expect(table(after).mode, TableMode.goldfish);
  });

  test('a solo and a goldfish match do not get in the way', () async {
    final cubit = open();
    await cubit.startSoloBot(playerDeck: red, seed: 1);
    expect(await cubit.resumeLocalMatch(.goldfish), isFalse);
    await cubit.startGoldfish(playerDeck: red, seed: 2);
    expect(await cubit.resumeLocalMatch(.soloBot), isTrue);
    expect(cubit.localReplayRecord?.seed, 1);
    expect(table(cubit).mode, TableMode.soloBot);
  });

  test('leaving the table keeps the match, and ending it does not', () async {
    final cubit = open();
    await cubit.startSoloBot(playerDeck: red);
    await cubit.reset();
    expect(await cubit.resumeLocalMatch(.soloBot), isTrue);
    await cubit.concede();
    expect(table(cubit).projectedState.isGameOver, isTrue);
    expect(storage.texts, isEmpty);
    expect(await open().resumeLocalMatch(.soloBot), isFalse);
  });

  test('ending a match keeps the one that another tab started', () async {
    final old = open();
    await old.startSoloBot(playerDeck: red, seed: 1);
    await open().startSoloBot(playerDeck: red, seed: 2);
    await old.concede();
    final after = open();
    expect(await after.resumeLocalMatch(.soloBot), isTrue);
    expect(after.localReplayRecord?.seed, 2);
  });

  test('the bot has another starter deck, if there is one', () async {
    Future<String?> botAgainst(DeckList deck, [CardCatalog? cards]) async {
      final cubit = open(cards);
      await cubit.startSoloBot(playerDeck: deck);
      return cubit.localReplayRecord?.p2Deck.name;
    }

    final blue = buildStarterDeck(.blue);
    expect(await botAgainst(red), blue.name);
    expect(await botAgainst(blue), red.name);
    expect(await botAgainst(buildEx02StarterDeck()), blue.name);
    final lanterns = buildDefaultCorsairCatalog(customPack: lanternPack());
    final [lights, shades] = lanterns.starterDecks;
    expect(await botAgainst(lights.deck, lanterns), 'Shades');
    expect(await botAgainst(shades.deck, lanterns), 'Lights');
  });

  test('a match does not go on when the server has another game', () async {
    // The same version, so that only the cards and the rules differ.
    final lanterns = buildDefaultCorsairCatalog(
      customPack: lanternPack({'version': catalog.manifest.version}),
    );
    await open().startSoloBot(playerDeck: red);
    expect(await open(lanterns).resumeLocalMatch(.soloBot), isFalse);
    await open(lanterns)
        .startSoloBot(playerDeck: lanterns.starterDecks.first.deck);
    expect(await open().resumeLocalMatch(.soloBot), isFalse);
    expect(await open(lanterns).resumeLocalMatch(.soloBot), isTrue);
  });

  test('without the cards of the match, nothing changes', () async {
    await open().startSoloBot(playerDeck: buildEx02StarterDeck());
    final starterOnly = open(buildStarterCatalog());
    expect(await starterOnly.resumeLocalMatch(.soloBot), isFalse);
    expect(starterOnly.state, isA<TableIdle>());

    // The cards can be back the next time, unless the player goes on here.
    await starterOnly.startSoloBot(
      playerDeck: red,
      seed: 3,
      replacesKept: false,
    );
    expect(await open().resumeLocalMatch(.soloBot), isTrue);
    await starterOnly.submitAction(
      starterOnly.localReplayRecord!.actions.isEmpty
          ? const ChooseTurnOrderAction(goFirst: true)
          : const MulliganAction(keepHand: true),
    );
    expect(LocalMatchStore(storage).load(.soloBot)?.record.seed, 3);
  });

  test('nothing to resume: empty, damaged, or no storage', () async {
    expect(await open().resumeLocalMatch(.soloBot), isFalse);
    for (final text in ['', '{}', '[]', '{"mode":"online"}']) {
      storage.write('local_match.soloBot', text);
      expect(await open().resumeLocalMatch(.soloBot), isFalse);
    }
    final without = TableCubit(catalog: catalog);
    addTearDown(without.close);
    await without.startSoloBot(playerDeck: red);
    expect(await without.resumeLocalMatch(.soloBot), isFalse);
  });

  test('a full device does not stop the match', () async {
    storage.isFull = true;
    final cubit = open();
    await cubit.startSoloBot(playerDeck: red);
    await play(cubit, 3);
    expect(table(cubit).errorBanner, isNull);
  });

  group('play again', () {
    test('starts the same match with other cards', () async {
      final cubit = open();
      await cubit.startSoloBot(
        playerDeck: red,
        botDeck: buildStarterDeck(.green),
        difficulty: .tactical,
        seed: 5,
        playerHandle: 'Captain',
        botHandle: 'Solo Bot (Tactical)',
      );
      expect(cubit.canPlayAgain, isFalse);
      await cubit.playAgain();
      expect(cubit.localReplayRecord!.seed, 5);

      await cubit.concede();
      expect(cubit.canPlayAgain, isTrue);
      // A second tap in the same moment does nothing.
      await [cubit.playAgain(), cubit.playAgain()].wait;

      final record = cubit.localReplayRecord!;
      expect(record.seed, isNot(5));
      expect(record.p1Deck.toJson(), red.toJson());
      expect(record.p2Deck.toJson(), buildStarterDeck(.green).toJson());
      expect(cubit.botDifficulty, BotDifficulty.tactical);
      expect(table(cubit).p1Handle, 'Captain');
      expect(table(cubit).p2Handle, 'Solo Bot (Tactical)');
      expect(table(cubit).isPlaying, isTrue);
      expect(cubit.canPlayAgain, isFalse);

      // It can go on after a reload, also before the first action.
      final reloaded = open();
      expect(await reloaded.resumeLocalMatch(.soloBot), isTrue);
      expect(reloaded.localReplayRecord!.seed, record.seed);
    });

    test('keeps the style of the bot', () async {
      final cubit = open();
      await cubit.startSoloBot(
        playerDeck: red,
        difficulty: .planning,
        style: .careful,
      );
      await cubit.concede();
      await cubit.playAgain();
      expect(cubit.botDifficulty, BotDifficulty.planning);
      expect(cubit.botStyle, BotStyle.careful);
    });

    test('works for goldfish', () async {
      final cubit = open();
      await cubit.startGoldfish(playerDeck: red, seed: 5);
      await cubit.concede();
      await cubit.playAgain();
      expect(table(cubit).mode, TableMode.goldfish);
      expect(table(cubit).p2Handle, 'Goldfish');
      expect(table(cubit).isPlaying, isTrue);
      expect(cubit.localReplayRecord!.seed, isNot(5));
    });

    test('is not for the matches of another mode, or a replay', () async {
      final run = TableCubit(
        catalog: catalog,
        localMatches: LocalMatchStore(storage, slot: 'run'),
      );
      addTearDown(run.close);
      await run.startSoloBot(playerDeck: red, matchId: 'fight-3');
      await run.concede();
      expect(run.canPlayAgain, isFalse);

      final cubit = open();
      expect(cubit.canPlayAgain, isFalse);
      await cubit.startSoloBot(
        playerDeck: red,
        terms: const MatchTerms(p1: SeatTerms(extraCards: 1)),
      );
      await cubit.concede();
      expect(cubit.canPlayAgain, isFalse);

      await cubit.startSoloBot(playerDeck: red);
      await cubit.concede();
      await cubit.openLocalReplay();
      expect(cubit.canPlayAgain, isFalse);
    });
  });
}
