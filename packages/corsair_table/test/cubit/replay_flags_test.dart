import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:corsair_table/src/ui/table_effects.dart' show readingTime;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  late MemoryAppStorage storage;
  late ReplayRecord record;

  setUpAll(() async {
    final bots = TableCubit(catalog: catalog);
    await bots.watchBots(
      p1: BotPlayer(deck: buildStarterDeck(.red)),
      p2: BotPlayer(deck: buildStarterDeck(.blue)),
      p1Handle: 'Red',
      p2Handle: 'Blue',
      seed: 7,
    );
    for (var i = 0; i < 20; i++) {
      bots.stepReplay(1);
    }
    record = (bots.state as TableActive).replayRecord!;
    await bots.close();
  });

  setUp(() => storage = MemoryAppStorage());

  TableActive table(TableCubit cubit) => cubit.state as TableActive;

  Future<TableCubit> open({ReplayRecord? other, int step = 0}) async {
    final cubit = TableCubit(
      catalog: catalog,
      flagStore: ReplayFlagStore(storage),
    );
    addTearDown(cubit.close);
    await cubit.loadReplay(record: other ?? record, initialStep: step);
    return cubit;
  }

  test('the replay pauses at a flag, and goes on from there', () async {
    final cubit = await open(step: 3);
    expect(cubit.setReplayFlag(const ReplayFlag(step: 3)), isTrue);
    cubit
      ..setReplayFlag(const ReplayFlag(step: 6))
      ..seekReplay(0);
    fakeAsync((async) {
      final step = cubit.replayStepInterval;
      cubit.toggleReplayAutoPlay();
      async.elapse(step * 10);
      expect(table(cubit).replayStep, 3);
      expect(table(cubit).replayPlaying, isFalse);

      cubit.toggleReplayAutoPlay();
      async.elapse(step * 10);
      expect(table(cubit).replayStep, 6);

      cubit
        ..removeReplayFlags(step: 3)
        ..seekReplay(0)
        ..toggleReplayAutoPlay();
      async.elapse(step * 5);
      expect(table(cubit).replayStep, 5);
      expect(table(cubit).replayPlaying, isTrue);
      cubit.pauseReplay();
    });
  });

  /// A replay in which cards are revealed.
  Future<TableCubit> openWithReveals() async {
    final bots = TableCubit(catalog: catalog);
    await bots.watchBots(
      p1: BotPlayer(deck: buildStarterDeck(.red)),
      p2: BotPlayer(deck: buildStarterDeck(.blue)),
      p1Handle: 'Red',
      p2Handle: 'Blue',
      seed: 7,
    );
    for (var i = 0; i < 60; i++) {
      bots.stepReplay(1);
    }
    final cubit = await open(other: table(bots).replayRecord);
    await bots.close();
    return cubit;
  }

  test('auto-play waits until revealed cards have been read', () async {
    final cubit = await openWithReveals();
    fakeAsync((async) {
      final interval = cubit.replayStepInterval;
      var waits = 0;
      cubit.toggleReplayAutoPlay();
      while (table(cubit).replayPlaying) {
        final before = table(cubit);
        async.elapse(interval);
        final after = table(cubit);
        expect(after.replayStep, before.replayStep! + 1);
        final toRead = readingTime(before, after);
        final steps = (toRead.inMicroseconds / interval.inMicroseconds).ceil();
        if (steps < 2 || !after.replayPlaying) continue;
        waits++;
        async.elapse(interval * (steps - 1));
        expect(table(cubit).replayStep, after.replayStep);
      }
      expect(waits, greaterThan(0));
    });
  });

  test('a flag holds longer for many revealed cards', () {
    const long = Duration(seconds: 5);
    expect(ReplayFlag.waitFor(long), long);
    expect(ReplayFlag.waitFor(.zero), ReplayFlag.waitTime);
  });

  test('neither a flag nor another speed cuts that short', () async {
    final cubit = await openWithReveals();
    // The step that takes the longest to read.
    var at = 0;
    var toRead = Duration.zero;
    cubit.seekReplay(0);
    for (var i = 1; i < table(cubit).replayTotalSteps!; i++) {
      final before = table(cubit);
      cubit.stepReplay(1);
      final time = readingTime(before, table(cubit));
      if (time > toRead) (at, toRead) = (i, time);
    }
    final interval = cubit.replayStepInterval;
    expect(toRead, greaterThan(interval * 2));
    const short = Duration(milliseconds: 100);
    fakeAsync((async) {
      cubit
        ..seekReplay(at - 1)
        ..toggleReplayAutoPlay();
      async.elapse(interval);
      expect(table(cubit).replayStep, at);
      cubit.toggleReplaySpeed();
      async.elapse(toRead - short);
      expect(table(cubit).replayStep, at);
      async.elapse(interval);
      expect(table(cubit).replayStep, greaterThan(at));

      cubit
        ..setReplayFlag(ReplayFlag(step: at, stop: .wait))
        ..seekReplay(at - 1)
        ..toggleReplayAutoPlay();
      async.elapse(interval * 0.5);
      expect(table(cubit).replayStep, at);
      async.elapse(ReplayFlag.waitFor(toRead) - short);
      expect(table(cubit).replayStep, at);
      async.elapse(short);
      expect(table(cubit).replayStep, at + 1);
      cubit.pauseReplay();
    });
  });

  test('a flag can wait and then play on', () async {
    final cubit = await open();
    cubit
      ..setReplayFlag(const ReplayFlag(step: 2, stop: .wait))
      ..setReplayFlag(const ReplayFlag(step: 3, stop: .wait));
    fakeAsync((async) {
      final step = cubit.replayStepInterval;
      const wait = ReplayFlag.waitTime;
      cubit.toggleReplayAutoPlay();
      async.elapse(step * 2 + wait * 0.9);
      expect(table(cubit).replayStep, 2);
      expect(table(cubit).replayPlaying, isTrue);
      async.elapse(wait * 0.2);
      expect(table(cubit).replayStep, 3);
      async.elapse(wait * 0.9);
      expect(table(cubit).replayStep, 4);
      async.elapse(step);
      expect(table(cubit).replayStep, 5);

      // Whoever pauses while it waits is not taken along.
      cubit
        ..seekReplay(1)
        ..toggleReplayAutoPlay();
      async.elapse(step + wait * 0.5);
      cubit.pauseReplay();
      async.elapse(wait * 3);
      expect(table(cubit).replayStep, 2);
    });
  });

  test('another speed does not cut the wait short', () async {
    final cubit = await open();
    cubit.setReplayFlag(const ReplayFlag(step: 2, stop: .wait));
    fakeAsync((async) {
      final step = cubit.replayStepInterval;
      const wait = ReplayFlag.waitTime;
      cubit.toggleReplayAutoPlay();
      async.elapse(step * 2);
      cubit
        ..toggleReplaySpeed()
        ..setReplayFlag(const ReplayFlag(step: 2, stop: .wait, speed: 0.5));
      async.elapse(wait * 0.9);
      expect(table(cubit).replayStep, 2);
      async.elapse(wait * 0.1);
      expect(table(cubit).replayStep, 3);
      // Then the new one counts.
      async.elapse(step * 1.9);
      expect(table(cubit).replayStep, 3);
      async.elapse(step * 0.1);
      expect(table(cubit).replayStep, 4);
      cubit.pauseReplay();
    });
  });

  test('a flag changes the speed from there on, and only there', () async {
    final cubit = await open();
    cubit
      ..toggleReplaySpeed()
      ..setReplayFlag(const ReplayFlag(step: 2, stop: .none, speed: 0.5))
      ..setReplayFlag(const ReplayFlag(step: 4, speed: 1));
    expect(table(cubit).replaySpeed, 2);
    fakeAsync((async) {
      final step = cubit.replayStepInterval;
      cubit.toggleReplayAutoPlay();
      async.elapse(step);
      expect(table(cubit).replayStep, 2);
      expect(table(cubit).replaySpeed, 0.5);
      async.elapse(step * 1.9);
      expect(table(cubit).replayStep, 2);
      async.elapse(step * 2.1);
      expect(table(cubit).replayStep, 4);
      expect(table(cubit).replaySpeed, 1);
      expect(table(cubit).replayPlaying, isFalse);
    });
    // The player has chosen this one for the beginning.
    cubit.seekReplay(0);
    expect(table(cubit).replaySpeed, 2);
    // What they choose after a flag stays until the next one.
    cubit
      ..seekReplay(2)
      ..toggleReplaySpeed()
      ..stepReplay(1);
    expect(table(cubit).replaySpeed, 1);
    cubit
      ..seekReplay(1)
      ..seekReplay(3);
    expect(table(cubit).replaySpeed, 0.5);
    cubit.removeReplayFlags();
    expect(table(cubit).replaySpeed, 2);
  });

  test('a note stays for some steps while the replay plays', () {
    final flags = ReplayFlags(const [
      ReplayFlag(step: 5, note: 'Second'),
      ReplayFlag(step: 2, note: 'First'),
      ReplayFlag(step: 6),
    ]);
    String? note(int step, {bool isPlaying = false}) =>
        flags.noteAt(step, isPlaying: isPlaying);
    expect([note(1), note(2), note(3)], [null, 'First', null]);
    expect(note(1, isPlaying: true), isNull);
    expect(note(4, isPlaying: true), 'First');
    expect(note(6, isPlaying: true), 'Second');
    expect(note(8, isPlaying: true), 'Second');
    expect(note(9, isPlaying: true), isNull);
  });

  test('the flags are there when the same replay opens again', () async {
    final first = await open();
    const flag = ReplayFlag(step: 4, stop: .wait, speed: 2, note: 'Why?');
    first.setReplayFlag(flag);
    // A copy, in which another checkpoint was set.
    final copy = ReplayRecord.fromJson(record.withCheckpoints([3]).toJson());
    expect(table(await open(other: copy)).replayFlags.all, [flag]);
    // The same deal, but played in another way.
    final shorter = ReplayRecord(
      matchId: record.matchId,
      packVersion: record.packVersion,
      seed: record.seed,
      p1Deck: record.p1Deck,
      p2Deck: record.p2Deck,
      actions: record.actions.take(10).toList(),
    );
    expect(table(await open(other: shorter)).replayFlags.all, isEmpty);

    (await open()).removeReplayFlags(step: 4);
    expect(storage.texts, isEmpty);
  });

  test('without room, a flag works until the replay closes', () async {
    final cubit = await open();
    storage.isFull = true;
    expect(cubit.setReplayFlag(const ReplayFlag(step: 4)), isFalse);
    expect(table(cubit).replayFlags.at(4), isNotNull);
    expect(table(await open()).replayFlags.all, isEmpty);
  });

  test('the flags are still there after a try', () async {
    storage.isFull = true;
    final cubit = await open(step: 2);
    cubit
      ..setReplayFlag(const ReplayFlag(step: 2, speed: 2))
      ..playFromHere();
    expect(table(cubit).isTry, isTrue);
    expect(table(cubit).replayFlags.all, isEmpty);
    await cubit.backToReplay();
    expect(table(cubit).replayFlags.all, hasLength(1));
    expect(table(cubit).replaySpeed, 2);
  });

  test(
    'works in a match that two bots still play, which is not kept',
    () async {
      final cubit = TableCubit(
        catalog: catalog,
        flagStore: ReplayFlagStore(storage),
      );
      addTearDown(cubit.close);
      await cubit.watchBots(
        p1: BotPlayer(deck: buildStarterDeck(.red)),
        p2: BotPlayer(deck: buildStarterDeck(.blue)),
        p1Handle: 'Red',
        p2Handle: 'Blue',
      );
      cubit.pauseReplay();
      for (var i = 0; i < 3; i++) {
        cubit.stepReplay(1);
      }
      cubit
        ..setReplayFlag(const ReplayFlag(step: 3))
        ..setReplayFlag(const ReplayFlag(step: 5))
        ..seekReplay(0);
      fakeAsync((async) {
        for (final step in [3, 5]) {
          cubit.toggleReplayAutoPlay();
          async.elapse(cubit.replayStepInterval * 10);
          expect(table(cubit).replayStep, step);
        }
      });
      expect(storage.texts, isEmpty);
    },
  );

  test('a try from a checkpoint leads to the flags of its own match', () async {
    final cubit = await open(step: 15);
    cubit.setReplayFlag(const ReplayFlag(step: 15));
    await cubit.startSoloBot(playerDeck: buildStarterDeck(.red), seed: 3);
    cubit.markMoment();
    await cubit.concede();
    final own = cubit.buildLocalReplay()!;
    ReplayFlagStore(storage)
        .save(own, ReplayFlags(const [ReplayFlag(step: 0, note: 'Own')]));
    cubit.backToCheckpoint(cubit.checkpoints.single);
    expect(table(cubit).isTry, isTrue);
    await cubit.backToReplay();
    expect(table(cubit).replayRecord!.matchId, own.matchId);
    expect(table(cubit).replayFlags.all.single.note, 'Own');
  });

  group('the store', () {
    ReplayRecord replay(int seed) => ReplayRecord(
      matchId: 'match',
      packVersion: '1',
      seed: seed,
      p1Deck: record.p1Deck,
      p2Deck: record.p2Deck,
      actions: const [],
    );
    final flags = ReplayFlags(const [ReplayFlag(step: 0)]);

    test('lets the replay go whose flags are the oldest', () {
      final store = ReplayFlagStore(storage, maxReplays: 2)
        ..save(replay(1), flags)
        ..save(replay(2), flags)
        ..save(replay(1), flags)
        ..save(replay(3), flags);
      expect(
        [for (var i = 1; i < 4; i++) store.load(replay(i)).all.length],
        [1, 0, 1],
      );
    });

    test('a restore adds only what is missing and has room', () {
      final here = ReplayFlagStore(storage, maxReplays: 2)
        ..save(replay(1), flags);
      final others = {
        replayChecksum(replay(1)): ReplayFlags(const [
          ReplayFlag(step: 0, note: 'Other'),
        ]),
        replayChecksum(replay(2)): flags,
        replayChecksum(replay(3)): flags,
      };
      expect(here.restore(others), (added: 1, noRoom: 1));
      expect(here.load(replay(1)), flags);
      expect(here.load(replay(3)), flags);
      expect(here.restore({replayChecksum(replay(3)): flags}), (
        added: 0,
        noRoom: 0,
      ));
      storage.isFull = true;
      expect(ReplayFlagStore(storage).restore(others), (added: 0, noRoom: 1));
    });

    test('damaged flags do not take the others along', () {
      final store = ReplayFlagStore(storage)..save(replay(1), flags);
      final text = storage.read('replay_flags')!;
      storage.write(
        'replay_flags',
        text.replaceFirst('{', '{"x":[{"step":1,"stop":"dance"}],"y":3,'),
      );
      expect(store.loadAll().values, [flags]);
      for (final speed in ['3', '-1', '1e400']) {
        storage.write(
          'replay_flags',
          text.replaceFirst('"stop"', '"speed":$speed,"stop"'),
        );
        expect(store.loadAll(), isEmpty, reason: speed);
      }
      storage.write('replay_flags', '[');
      expect(store.load(replay(1)).all, isEmpty);
      expect(store.save(replay(1), flags), isTrue);
      store.forgetAll();
      expect(storage.texts, isEmpty);
    });
  });
}
