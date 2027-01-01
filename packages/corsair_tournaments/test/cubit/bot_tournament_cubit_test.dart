import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../held_pair_player.dart';

class _Errors extends BlocObserver {
  final List<Object> seen = [];

  @override
  void onError(BlocBase<Object?> bloc, Object error, StackTrace stackTrace) {
    seen.add(error);
    super.onError(bloc, error, stackTrace);
  }
}

void main() {
  final catalog = buildDefaultCorsairCatalog();
  late MemoryAppStorage storage;
  late List<HeldPairPlayer> players;
  var seed = 0;

  setUp(() {
    storage = MemoryAppStorage();
    players = [];
    seed = 0;
  });

  BotTournamentCubit open({CardCatalog? cards}) {
    final cubit = BotTournamentCubit(
      catalog: cards ?? catalog,
      store: BotTournamentStore(storage),
      openPlayer: (_) {
        players.add(HeldPairPlayer());
        return players.last;
      },
      newSeed: () => ++seed,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  void start(BotTournamentCubit cubit, {int count = 4, int? bracketSize}) =>
      cubit.start(
        deck: buildStarterDeck(.red),
        playerName: 'Me',
        players: count,
        difficulty: .novice,
        bracketSize: bracketSize,
      );

  Tournament shown(BotTournamentCubit cubit) => cubit.state.run!.tournament;

  void win(BotTournamentCubit cubit) =>
      cubit.gameEnded(cubit.myGame!.id, hasWon: true);

  test('the bots play while the person does, and then it goes on', () async {
    final cubit = open();
    expect(cubit.state.run, isNull);
    expect(players, isEmpty);
    start(cubit);
    await pumpEventQueue();
    expect(players.single.asked.single.isSingle, isTrue);
    win(cubit);
    expect(cubit.myGame, isNull);
    players.single.answer(0);
    await pumpEventQueue();
    expect(shown(cubit).rounds, hasLength(2));
    expect(cubit.myGame, isNotNull);
  });

  test('threads end when the bots have nothing to play', () async {
    final cubit = open();
    start(cubit);
    await pumpEventQueue();
    players.single.answer(0);
    await pumpEventQueue();
    expect(players.single.isClosed, isTrue);
    win(cubit);
    await pumpEventQueue();
    expect(players, hasLength(2));
  });

  test('it goes on after the app was closed, to the same end', () async {
    Future<String> play({required bool closes}) async {
      storage = MemoryAppStorage();
      players = [];
      seed = 0;
      var cubit = open();
      start(cubit, count: 8, bracketSize: 2);
      while (!shown(cubit).isOver) {
        await pumpEventQueue();
        if (closes) {
          await cubit.close();
          cubit = open();
          await pumpEventQueue();
        }
        if (cubit.myGame != null) {
          win(cubit);
        }
        if (players.lastOrNull case final player? when !player.isClosed) {
          player.answerAll();
        }
      }
      expect(TournamentRules.ranking(shown(cubit)).first, 0);
      return jsonEncode(cubit.state.run!.toJson());
    }

    expect(await play(closes: true), await play(closes: false));
  });

  test('two tabs add up', () async {
    final one = open();
    start(one, count: 8);
    final other = open();
    await pumpEventQueue();
    win(one);
    players.last.answer(1);
    await pumpEventQueue();
    final pairings = shown(other).rounds.single.pairings;
    expect(pairings.where((pairing) => pairing.isOver), hasLength(2));
    expect(other.myGame, isNull);
  });

  test('a game that ends after the cubit has closed still counts', () async {
    final old = open();
    start(old);
    final game = old.myGame!;
    await old.close();
    old.gameEnded(game.id, hasWon: false);
    final now = open();
    expect(shown(now).pairingOf(0)!.winner, game.p2);
  });

  test('results of a tournament that was replaced change nothing', () async {
    final cubit = open();
    start(cubit);
    await pumpEventQueue();
    final game = cubit.myGame!;
    start(cubit);
    final before = jsonEncode(shown(cubit).toJson());
    players.single.answer(0);
    cubit.gameEnded(game.id, hasWon: true);
    await pumpEventQueue();
    expect(jsonEncode(shown(cubit).toJson()), before);
    // And the bots of the new one play.
    players.single.answer(0);
    await pumpEventQueue();
    expect(
      shown(cubit).rounds.single.pairings.where((pairing) => pairing.isOver),
      hasLength(1),
    );
  });

  test(
    'a game that fails is decided by chance, and the others are not',
    () async {
      final errors = _Errors();
      final before = Bloc.observer;
      Bloc.observer = errors;
      addTearDown(() => Bloc.observer = before);
      final cubit = open();
      start(cubit, count: 8);
      await pumpEventQueue();
      players.single.fail();
      await pumpEventQueue();
      expect(players.single.asked, hasLength(1));
      players.single.fail();
      await pumpEventQueue();
      for (var i = 0; i < 2; i++) {
        players.single.answer(0);
        await pumpEventQueue();
      }
      expect(errors.seen, hasLength(2));
      expect(BotTournamentRules.botGames(cubit.state.run!), isEmpty);
      expect(cubit.myGame, isNotNull);
    },
  );

  test('after leaving, the bots end it', () async {
    final cubit = open();
    start(cubit);
    cubit.leave(cubit.state.run!);
    while (!shown(cubit).isOver) {
      await pumpEventQueue();
      players.last.answerAll();
      await pumpEventQueue();
    }
    expect(TournamentRules.ranking(shown(cubit)).last, 0);
  });

  test('with other cards, it waits for the person', () async {
    final first = open();
    start(first);
    final kept = jsonEncode(first.state.run!.toJson());
    await first.close();
    players = [];
    // Without the cards of one bot, which is not the next opponent.
    final gone = first
        .state
        .run!
        .entrants[BotTournamentRules.botGames(first.state.run!).first.p1]
        .deck
        .leaderId;
    final cards = CardCatalog.merge([
      for (final pack in catalog.packs)
        CardPackManifest.fromJson({
          ...pack.toJson(),
          'starterDecks': const <Object?>[],
          'cards': [
            for (final card in pack.cards)
              if (card.id != gone) card.toJson(),
          ],
        }),
    ]);
    final cubit = open(cards: cards);
    await pumpEventQueue();
    expect(cubit.state.illegal, isNotEmpty);
    expect(cubit.myGame, isNull);
    expect(players, isEmpty);
    expect(jsonEncode(BotTournamentStore(storage).load()!.toJson()), kept);
    cubit.dropIllegal();
    expect(cubit.state.illegal, isEmpty);
  });

  test('without room on the device, it goes on for now', () {
    storage.isFull = true;
    final cubit = open();
    start(cubit);
    expect(cubit.state.isSaved, isFalse);
    win(cubit);
    expect(shown(cubit).pairingOf(0)!.winner, 0);
  });

  test('what a backup brought back takes the place of what had no room', () {
    final other = open();
    start(other);
    final text = storage.read('bot_tournament')!;
    storage
      ..remove('bot_tournament')
      ..isFull = true;
    final cubit = open();
    start(cubit);
    cubit.refresh();
    expect(cubit.state.run!.seed, 2);
    storage
      ..isFull = false
      ..write('bot_tournament', text);
    cubit.refresh();
    expect(cubit.state.run!.seed, 1);
    expect(cubit.state.isSaved, isTrue);
    win(cubit);
    expect(BotTournamentStore(storage).load()!.seed, 1);
  });

  test('what cannot be read is no tournament', () {
    storage.write('bot_tournament', '{"seed": "x"}');
    expect(open().state.run, isNull);
  });
}
