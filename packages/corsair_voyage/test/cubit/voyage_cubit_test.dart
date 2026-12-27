import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final engine = VoyageEngine(buildDefaultCorsairCatalog());
  late MemoryAppStorage storage;

  setUp(() => storage = MemoryAppStorage());

  VoyageCubit open() {
    final cubit = VoyageCubit(
      engine: engine,
      store: VoyageStore(storage),
      newSeed: () => 7,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  VoyageRun runOf(VoyageCubit cubit) => (cubit.state as VoyageUnderway).run;

  /// Sets out and goes to the first fight.
  VoyageCubit sailing() {
    final cubit = open();
    final leader = (cubit.state as VoyageChoosing).leaders.first;
    return cubit
      ..start(leader.id)
      ..act((run) => engine.sail(run, 0));
  }

  test('only an offered Leader can set out', () {
    final cubit = open();
    final choosing = cubit.state as VoyageChoosing;
    expect(choosing.leaders, hasLength(3));
    expect(choosing.replacesRun, isFalse);
    cubit.start('EX01-002');
    expect(cubit.state, same(choosing));
    cubit.start(choosing.leaders.last.id);
    expect(runOf(cubit).leaderId, choosing.leaders.last.id);
    expect(runOf(cubit).seed, 7);
  });

  test('a voyage goes on after a restart', () {
    final cubit = sailing();
    final again = open();
    expect(runOf(again).toJson(), runOf(cubit).toJson());
    expect(again.fight!.id, cubit.fight!.id);
  });

  test('each fight counts once', () {
    final cubit = sailing();
    final id = cubit.fight!.id;
    cubit.fightEnded(id, hasWon: false);
    expect(runOf(cubit).lives, 2);
    // The next try is another fight, so that the old end cannot count again.
    expect(cubit.fight!.id, isNot(id));
    cubit.fightEnded(id, hasWon: false);
    expect(runOf(cubit).lives, 2);

    cubit.fightEnded(cubit.fight!.id, hasWon: true, lifeLeft: 2);
    expect(runOf(cubit).wins, 1);
    expect(runOf(cubit).stop, isA<AtReward>());
    expect(cubit.fight, isNull);
  });

  group('two tabs', () {
    VoyageRun kept() => VoyageStore(storage).load()!;

    test('count a fight once', () {
      final one = sailing();
      final two = open();
      final id = one.fight!.id;
      one.fightEnded(id, hasWon: true);
      two.fightEnded(id, hasWon: false);
      expect(runOf(two).wins, 1);
      expect(runOf(two).lives, 3);
    });

    test('a step on an old page only shows where the voyage is now', () {
      final one = sailing();
      one.fightEnded(one.fight!.id, hasWon: true);
      final two = open();
      one
        ..act(engine.leave)
        ..act((run) => engine.sail(run, 0));
      final now = kept().toJson();
      two.act(engine.leave);
      expect(kept().toJson(), now);
      expect(runOf(two).toJson(), now);
      // From here on, it goes on as usual.
      two.fightEnded(two.fight!.id, hasWon: false);
      expect(kept().lives, 2);
    });

    test('no new voyage replaces one that has started since', () {
      final late = open();
      final one = sailing();
      late.start((late.state as VoyageChoosing).leaders.last.id);
      expect(runOf(late).toJson(), runOf(one).toJson());
      expect(kept().toJson(), runOf(one).toJson());
    });

    test('the end of an old voyage does not end the next', () {
      final one = sailing()..act(engine.giveUp);
      final two = open();
      one.startAgain();
      final leader = (one.state as VoyageChoosing).leaders.first;
      one.start(leader.id);
      two.startAgain();
      expect(kept().stop, isA<OnMap>());
      expect(runOf(two).stop, isA<OnMap>());
    });

    test('a voyage that was given up does not come back', () {
      final one = sailing();
      final two = open();
      one
        ..act(engine.giveUp)
        ..startAgain();
      two.act((run) => engine.finishFight(run, fightId: '', hasWon: true));
      expect(two.state, isA<VoyageChoosing>());
      expect(VoyageStore(storage).load(), isNull);
    });

    test('one with older cards leaves the voyage of the other alone', () {
      final old = sailing();
      final other = VoyageRun(
        seed: 1,
        leaderId: 'OTHER-001',
        deck: const {'OTHER-002': 36},
        lives: 3,
        gold: 0,
      );
      VoyageStore(storage).save(other);
      old.fightEnded(old.fight!.id, hasWon: true);
      expect(kept().leaderId, 'OTHER-001');
      expect((old.state as VoyageChoosing).replacesRun, isTrue);
    });
  });

  test('a fight counts even if the player has left the voyage', () async {
    final cubit = sailing();
    final id = cubit.fight!.id;
    await cubit.close();
    cubit.fightEnded(id, hasWon: true);
    expect(runOf(open()).wins, 1);
    // But not once another tab has gone on.
    cubit.fightEnded(id, hasWon: false);
    expect(runOf(open()).lives, 3);
  });

  test('a full device is told apart, and the voyage goes on', () {
    final cubit = sailing();
    storage.isFull = true;
    cubit.fightEnded(cubit.fight!.id, hasWon: true);
    expect((cubit.state as VoyageUnderway).isSaved, isFalse);
    expect(runOf(cubit).wins, 1);
    cubit.act(engine.leave);
    expect(runOf(cubit).stop, isA<OnMap>());
    storage.isFull = false;
    cubit.act((run) => engine.sail(run, 0));
    expect((cubit.state as VoyageUnderway).isSaved, isTrue);
  });

  test('a new voyage starts only once the old one is over', () {
    final cubit = sailing()..startAgain();
    expect(cubit.state, isA<VoyageUnderway>());
    cubit
      ..act(engine.giveUp)
      ..startAgain();
    expect(cubit.state, isA<VoyageChoosing>());
    expect(open().state, isA<VoyageChoosing>());
  });

  test('a voyage with other cards stays until a new one replaces it', () {
    final kept = VoyageRun(
      seed: 1,
      leaderId: 'OTHER-001',
      deck: const {'OTHER-002': 36},
      lives: 3,
      gold: 0,
    );
    VoyageStore(storage).save(kept);
    final cubit = open();
    expect((cubit.state as VoyageChoosing).replacesRun, isTrue);
    expect(VoyageStore(storage).load()!.leaderId, 'OTHER-001');
  });

  test('damaged storage is a fresh start', () {
    storage.write('voyage_run', '{"seed":"x"}');
    expect(open().state, isA<VoyageChoosing>());
  });

  test('without Leaders there is no voyage', () {
    final cubit = VoyageCubit(
      engine: VoyageEngine(
        buildDefaultCorsairCatalog(),
        content: const VoyageContent(leaders: ['EX01-002']),
      ),
      store: VoyageStore(storage),
    );
    addTearDown(cubit.close);
    expect(cubit.state, isA<VoyageUnavailable>());
  });
}
