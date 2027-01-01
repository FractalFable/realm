import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_voyage/corsair_voyage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

import '../runs.dart';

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

  group('what a player has reached', () {
    VoyageChoosing choosing(VoyageCubit cubit) => cubit.state as VoyageChoosing;

    test('is nothing at first', () {
      final cubit = open();
      final first = choosing(cubit);
      expect((first.level, first.openLevel), (1, 1));
      expect(first.beaten, isEmpty);
      expect(first.others, isEmpty);
      cubit
        ..chooseLevel(2)
        ..chooseLevel(0);
      expect(cubit.state, same(first));
    });

    test('a boss that was beaten can set out, whatever comes later', () {
      final cubit = sailing()
        ..act((_) => beatenBoss(engine, sea: 1))
        ..act(engine.leave)
        ..act(engine.giveUp)
        ..startAgain();
      final [boss] = choosing(cubit).beaten;
      expect(choosing(cubit).others, isEmpty);
      expect(choosing(cubit).leaders, hasLength(3));
      expect(choosing(open()).beaten, [boss]);
      cubit.start(boss.id);
      expect(runOf(cubit).leaderId, boss.id);
      expect(runOf(open()).leaderId, boss.id);
    });

    test('a win opens the next level and every Leader', () {
      final cubit = sailing()
        ..act((_) => beatenBoss(engine))
        ..startAgain();
      expect((choosing(cubit).level, choosing(cubit).openLevel), (2, 2));
      expect(choosing(cubit).others, engine.leaders);
      cubit.chooseLevel(1);
      expect(choosing(cubit).level, 1);
      cubit
        ..chooseLevel(3)
        ..chooseLevel(2);
      final leader = engine.leaders.firstWhere(
        (leader) => !choosing(cubit).leaders.contains(leader),
      );
      cubit.start(leader.id);
      expect((runOf(cubit).leaderId, runOf(cubit).level), (leader.id, 2));
    });

    test('counts for a voyage that was won before there were levels', () {
      VoyageStore(storage).save(beatenBoss(engine));
      final cubit = open()..startAgain();
      expect(choosing(cubit).openLevel, 2);
    });

    test('grows with what another tab adds', () {
      final cubit = sailing();
      final other = VoyageProgress(won: 4, leaders: const {'VX01-L09'});
      VoyageStore(storage).saveProgress(other);
      cubit
        ..act((_) => beatenBoss(engine))
        ..startAgain();
      expect(choosing(cubit).openLevel, 5);
      expect(
        VoyageStore(storage).loadProgress().leaders,
        containsAll(['VX01-L09', choosing(cubit).beaten.last.id]),
      );
    });

    test('is not lost at once on a device that is full', () {
      final cubit = sailing();
      storage.isFull = true;
      cubit.act((_) => beatenBoss(engine));
      expect((cubit.state as VoyageUnderway).isSaved, isFalse);
      storage.isFull = false;
      cubit.act((run) => run.copyWith(gold: 1));
      expect((cubit.state as VoyageUnderway).isSaved, isTrue);
      expect(VoyageStore(storage).loadProgress().won, 1);
    });

    test('is saved once the voyage is out of the way, or says so', () {
      final won = beatenBoss(engine);
      VoyageStore(storage).save(won);
      storage.isFull = true;
      final cubit = open();
      expect((cubit.state as VoyageUnderway).isSaved, isFalse);
      cubit.startAgain();
      expect(choosing(cubit).isSaved, isFalse);
      cubit.chooseLevel(1);
      expect(choosing(cubit).isSaved, isFalse);
      expect(choosing(cubit).openLevel, 2);
      storage.isFull = false;
      cubit.start(choosing(cubit).leaders.first.id);
      expect(VoyageStore(storage).loadProgress().won, 1);
    });

    test('damaged, it starts again', () {
      storage.write('voyage_progress', '{"won":"x"}');
      expect(choosing(open()).openLevel, 1);
      storage.write('voyage_progress', '{"won":99,"leaders":["GONE-1"]}');
      expect(choosing(open()).openLevel, maxVoyageLevel);
      expect(choosing(open()).beaten, isEmpty);
    });
  });

  test('a survival run keeps its record, and another one comes next', () {
    final cubit = open()..chooseSurvival(isSurvival: true);
    final choosing = cubit.state as VoyageChoosing;
    expect(choosing.isSurvival, isTrue);
    cubit.start(choosing.leaders.first.id);
    expect(runOf(cubit).isSurvival, isTrue);
    cubit.act((run) => engine.sail(run, 0));
    cubit.fightEnded(cubit.fight!.id, hasWon: true);
    expect(cubit.survivedOn(1), 1);
    expect(runOf(open()).isSurvival, isTrue);
    cubit
      ..act(engine.giveUp)
      ..startAgain();
    final next = cubit.state as VoyageChoosing;
    expect(next.isSurvival, isTrue);
    expect(next.survived, {1: 1});
    cubit
      ..chooseSurvival(isSurvival: false)
      ..start(next.leaders.first.id);
    expect(runOf(cubit).isSurvival, isFalse);
    expect(open().survivedOn(1), 1);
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
