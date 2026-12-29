import 'package:corsair_arena/corsair_arena.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../runs.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = ArenaEngine(catalog);
  late MemoryAppStorage storage;
  late ArenaStore store;

  setUp(() {
    storage = MemoryAppStorage();
    store = ArenaStore(storage);
  });

  ArenaCubit open({ArenaEngine? other}) {
    var seed = 7;
    final cubit = ArenaCubit(
      engine: other ?? engine,
      store: store,
      newSeed: () => seed++,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  ArenaUnderway stateOf(ArenaCubit cubit) => cubit.state as ArenaUnderway;
  ArenaRun runOf(ArenaCubit cubit) => stateOf(cubit).run;

  test('a run is kept from the Leader on, and goes on after a reload', () {
    final cubit = open();
    expect(store.load(), isNull);
    final leader = engine.leaderOffers(runOf(cubit)).last;
    cubit
      ..act((run) => engine.chooseLeader(run, leader.id))
      ..act((run) => engine.pick(run, engine.offerIn(run)!.cards.first.id));
    expect(runOf(cubit).deckSize, 2);
    expect(runOf(open()).toJson(), runOf(cubit).toJson());
  });

  test('a match counts once, also after the player has left', () async {
    store.save(drafted(engine));
    final cubit = open();
    final match = cubit.match!;
    expect(cubit.match, same(match));
    await cubit.close();
    cubit
      ..matchEnded(match.id, hasWon: true)
      ..matchEnded(match.id, hasWon: true);
    final again = open()..matchEnded(match.id, hasWon: false);
    expect((runOf(again).wins, runOf(again).losses), (1, 0));
    expect(again.match, isNull);
  });

  test('a step of another tab wins', () {
    store.save(drafted(engine));
    final first = open();
    final second = open();
    final id = first.match!.id;
    second.matchEnded(id, hasWon: false);
    // This tab shows the news instead of ending a run that has gone on.
    first.act(engine.retire);
    expect(runOf(first).losses, 1);
    expect(runOf(first).hasRetired, isFalse);
    first.act(engine.retire);
    expect(runOf(first).hasRetired, isTrue);
  });

  group('the best result', () {
    ArenaRun won(int wins) => drafted(engine).copyWith(wins: wins, losses: 2);

    test('stays when a worse run ends', () {
      store.save(won(4));
      final cubit = open()
        ..act((run) => after(engine, run, hasWon: false))
        ..startAgain();
      expect(stateOf(cubit).best, 4);
      expect(runOf(cubit).leaderId, isNull);
      expect(store.load(), isNull);
      store.save(won(1));
      final next = open()..act((run) => after(engine, run, hasWon: false));
      expect(stateOf(next).best, 4);
      expect(store.loadBest(), 4);
    });

    test('is nothing for a draft that was given up', () {
      store.save(begun(engine));
      final cubit = open()
        ..act(engine.retire)
        ..startAgain();
      expect(stateOf(cubit).best, isNull);
      expect(store.loadBest(), isNull);
    });

    test('of another tab counts, too', () {
      store.save(won(2));
      final cubit = open();
      store.saveBest(6);
      cubit.act((run) => after(engine, run, hasWon: false));
      expect(stateOf(cubit).best, 6);
    });
  });

  test('only a run that is over makes room for the next', () {
    store.save(drafted(engine));
    final cubit = open()..startAgain();
    expect(runOf(cubit).deckSize, 50);
  });

  test('a full device says so, and the run goes on', () {
    store.save(drafted(engine));
    final cubit = open();
    storage.isFull = true;
    final id = cubit.match!.id;
    cubit.matchEnded(id, hasWon: true);
    expect(stateOf(cubit).isSaved, isFalse);
    expect(runOf(cubit).wins, 1);
    storage.isFull = false;
    cubit.act(engine.skipTrade);
    expect(stateOf(cubit).isSaved, isTrue);
    expect(store.load()!.wins, 1);
  });

  test('a run that needs other cards stays until a new one begins', () {
    final foreign = drafted(engine).copyWith(leaderId: 'GONE-001');
    store.save(foreign);
    final cubit = open();
    expect(stateOf(cubit).replacesRun, isTrue);
    expect(store.load()!.toJson(), foreign.toJson());
    cubit.act(
      (run) => engine.chooseLeader(run, engine.leaderOffers(run).first.id),
    );
    expect(store.load()!.leaderId, isNot('GONE-001'));
    expect(stateOf(cubit).replacesRun, isFalse);
  });

  test('what cannot be read is no run', () {
    storage
      ..write('arena_run', '{"seed": "x"}')
      ..write('arena_best', 'many');
    expect(store.load(), isNull);
    expect(store.loadBest(), isNull);
    expect(runOf(open()).leaderId, isNull);
  });

  test('too few cards have no arena, and keep the run', () {
    store.save(drafted(engine));
    final few = CardCatalog.fromManifest(
      CardPackManifest(
        packId: 'few',
        name: 'Few',
        version: '1',
        cards: catalog.packs.first.cards.take(5).toList(),
      ),
    );
    final cubit = open(other: ArenaEngine(few));
    expect(cubit.state, isA<ArenaUnavailable>());
    expect(cubit.match, isNull);
    cubit.matchEnded('arena1_7_0_0', hasWon: true);
    expect(store.load()!.wins, 0);
  });
}
