import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_table/corsair_table.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';

/// Fails for whatever [fails] says.
class _BrokenEngine extends GameEngine {
  _BrokenEngine(super.catalog, this.fails);

  final EngineResult<GameState>? Function(PlayerSeat actor, GameAction action)
  fails;

  @override
  EngineResult<GameState> applyAction(
    GameState state,
    PlayerSeat actor,
    GameAction action,
  ) => fails(actor, action) ?? super.applyAction(state, actor, action);
}

/// Has no room for the list of the logs the first few times.
class _TightStorage(final AppStorage _inner, {required int listsRefused})
    implements AppStorage {
  int _left = listsRefused;

  @override
  String? read(String name) => _inner.read(name);

  @override
  bool write(String name, String text) =>
      (name != 'match_logs' || _left-- <= 0) && _inner.write(name, text);

  @override
  void remove(String name) => _inner.remove(name);
}

/// Has no room for the results the first few times.
class _FullStorage(final AppStorage _inner, {required int refused})
    implements AppStorage {
  int _left = refused;

  @override
  String? read(String name) => _inner.read(name);

  @override
  bool write(String name, String text) =>
      (name != 'match_results' || _left-- <= 0) && _inner.write(name, text);

  @override
  void remove(String name) => _inner.remove(name);
}

void main() {
  late MemoryAppStorage storage;
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);

  setUp(() => storage = MemoryAppStorage());

  MatchLogStore logs() => MatchLogStore(storage);

  TableCubit open({
    GameEngine? engine,
    String? appVersion,
    Duration? stepInterval,
  }) {
    final cubit = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage),
      matchLogs: logs(),
      engine: engine,
      appVersion: appVersion,
      opponentStepInterval: stepInterval ?? .zero,
    );
    addTearDown(cubit.close);
    return cubit;
  }

  /// Plays up to [count] actions the way a bot would.
  Future<void> play(TableCubit cubit, int count) async {
    for (var i = 0; i < count; i++) {
      final record = cubit.localReplayRecord!;
      final state = replayToStep(
        catalog,
        record,
        record.actions.length,
      ).valueOrNull!;
      if (state.isGameOver) {
        return;
      }
      await cubit.submitAction(SoloBot(catalog).chooseAction(state, .p1));
    }
  }

  group('the private log of a solo match', () {
    test('has hidden cards, and is kept once something was played', () async {
      final cubit = open();
      await cubit.startSoloBot(playerDeck: red, seed: 7, playerHandle: 'Ann');
      final opening = cubit.localReplayRecord!.actions.length;
      if (opening == 0) {
        expect(logs().ids, isEmpty);
      }
      await play(cubit, 12);
      final log = logs().loadAll().single;
      expect(log.mode, 'soloBot');
      expect(log.difficulty, 'standard');
      expect(log.style, isNull);
      expect(log.p1Handle, 'Ann');
      expect(log.result, isNull);
      expect(log.steps, hasLength(log.record.actions.length + 1));
      final lines = log.steps.expand((step) => step.log).join('\n');
      // What the bot has drawn, which the table never shows.
      expect(lines, matches(RegExp(r'P2 drew .+ \([A-Z0-9]+-\d+\)')));
      final shown = (cubit.state as TableActive).projectedState.log
          .map((entry) => entry.message)
          .join('\n');
      expect(shown, isNot(matches(RegExp(r'P2 drew .+ \([A-Z0-9]+-\d+\)'))));
    });

    test('goes on after the page was closed, and stays when the match is '
        'over', () async {
      final first = open();
      await first.startSoloBot(playerDeck: red, seed: 7);
      await play(first, 6);
      final before = logs().loadAll().single;

      final second = open();
      expect(await second.resumeLocalMatch(.soloBot), isTrue);
      await play(second, 400);
      final after = logs().loadAll().single;
      expect(after.id, before.id);
      expect(after.startedAt, before.startedAt);
      expect(after.steps.length, greaterThan(before.steps.length));
      expect(after.steps, hasLength(after.record.actions.length + 1));
      expect(after.result?.winner, isNotNull);
      expect(after.problems.where((p) => p.kind != .refused), isEmpty);
      expect(
        [for (final step in after.steps) step.check],
        [
          for (final step in MatchRecorder.replay(catalog, after.record)!.steps)
            step.check,
        ],
      );

      await second.startSoloBot(playerDeck: red, seed: 7);
      await play(second, 3);
      expect(logs().ids, hasLength(2));
    });

    test('says what it was played with, also after an update', () async {
      final first = open(appVersion: '1.0.0 (abc)');
      await first.startSoloBot(playerDeck: red, seed: 7);
      await play(first, 3);
      Future<List<MatchVersions>> goOn(String? version) async {
        final cubit = open(appVersion: version);
        expect(await cubit.resumeLocalMatch(.soloBot), isTrue);
        await play(cubit, 1);
        return logs().loadAll().single.versions;
      }

      final began = (await goOn('1.0.0 (abc)')).single;
      expect(began.step, 0);
      expect(began.app, '1.0.0 (abc)');
      expect(began.pack, catalog.manifest.packId);
      expect(began.packVersion, catalog.manifest.version);

      final before = logs().loadAll().single.record.actions.length;
      final [same, updated] = await goOn(null);
      expect(same.toJson(), began.toJson());
      expect(updated.step, before);
      expect(updated.app, isNull);
      expect(updated.toJson(), containsPair('app', null));
    });

    test('has what the bot compared, and players never see it', () async {
      final cubit = open();
      await cubit.startSoloBot(playerDeck: red, seed: 7, difficulty: .planning);
      await play(cubit, 12);
      final log = logs().loadAll().single;
      for (final (i, entry) in log.record.actions.indexed) {
        expect(
          log.steps[i + 1].bot,
          // It has a rule for who goes first.
          entry.actor == .p2 && entry.action is! ChooseTurnOrderAction
              ? isNotNull
              : isNull,
        );
      }
      final compared = [
        for (final step in log.steps)
          if (step.bot case final bot? when bot.moves.length > 1) bot,
      ];
      expect(compared, isNotEmpty);
      for (final move in compared.expand((bot) => bot.moves)) {
        expect(move.chance, inInclusiveRange(0, 1));
        expect(move.score, isNotNull);
      }
      final shown = '${(cubit.state as TableActive).projectedState.toJson()}';
      for (final word in ['chance', 'score', 'compared']) {
        expect(shown, isNot(contains(word)));
      }
    });

    test('has the moments that the player marked', () async {
      final cubit = open();
      expect(cubit.canMarkMoment, isFalse);
      expect(cubit.markMoment(), isFalse);
      await cubit.startSoloBot(playerDeck: red, seed: 7);
      await play(cubit, 4);
      final step = cubit.localReplayRecord!.actions.length;
      expect(cubit.markMoment(), isTrue);
      expect(cubit.markMoment(), isTrue);
      await play(cubit, 2);
      expect(cubit.markMoment(), isTrue);

      // They stay when the page is closed.
      final second = open();
      await second.resumeLocalMatch(.soloBot);
      expect(second.marks, hasLength(2));
      final log = logs().loadAll().single;
      expect(log.marks.first.step, step);
      expect(log.marks.first.table, contains('p2'));
      expect(log.marks.last.step, greaterThan(step));

      while (second.marks.length < 20) {
        await play(second, 1);
        expect(second.markMoment(), isTrue);
      }
      await play(second, 1);
      expect(second.markMoment(), isFalse);
      expect(second.marks, hasLength(20));
    });

    test('a mark from before the first action stays, too', () async {
      final first = open();
      // Finds a deal in which the player begins.
      var seed = 0;
      do {
        await first.startGoldfish(playerDeck: red, seed: ++seed);
      } while (first.localReplayRecord!.actions.isNotEmpty);
      logs().forgetAll();
      expect(first.markMoment(), isTrue);
      final id = logs().ids.single;

      final second = open();
      expect(await second.resumeLocalMatch(.goldfish), isTrue);
      expect(second.marks, hasLength(1));
      await play(second, 1);
      expect(logs().ids, [id]);
      expect(logs().loadAll().single.marks.single.step, 0);

      // Another match with the same cards has a log of its own.
      await second.startGoldfish(playerDeck: red, seed: seed);
      expect(second.marks, isEmpty);
    });

    test('a mark is where the player looks, not where the bot is', () async {
      final cubit = open(stepInterval: const Duration(hours: 1));
      await cubit.startSoloBot(playerDeck: red, seed: 7);
      while (!(cubit.state as TableActive).opponentActing) {
        await play(cubit, 1);
      }
      expect(cubit.markMoment(), isTrue);
      final seen = (cubit.state as TableActive).projectedState;
      final log = cubit.matchLog()!;
      final step = log.marks.single.step;
      expect(step, lessThan(log.record.actions.length));
      expect(log.record.actions[step - 1].seq, seen.sequence);
      expect(log.marks.single.turn, seen.turnNumber);
      cubit.skipOpponentSteps();
    });

    test('is made again if only the match was kept', () async {
      final first = open();
      await first.startSoloBot(playerDeck: red, seed: 7);
      await play(first, 6);
      logs().forgetAll();
      final second = open();
      await second.resumeLocalMatch(.soloBot);
      await play(second, 1);
      final log = logs().loadAll().single;
      expect(log.steps, hasLength(log.record.actions.length + 1));
    });

    test('has what was refused, and the note of the player', () async {
      final cubit = open();
      await cubit.startSoloBot(playerDeck: red, seed: 7);
      await play(cubit, 4);
      await cubit.submitAction(const PlayCardAction(handInstanceId: 'nothing'));
      final log = cubit.matchLog(note: 'It does nothing.')!;
      expect(log.problems.single.kind, MatchProblemKind.refused);
      expect(log.problems.single.action, isA<PlayCardAction>());
      expect(log.table, contains('p2'));
      expect(logs().loadAll().single.note, 'It does nothing.');
      expect(
        cubit.matchLog(note: 'Again.')!.note,
        'It does nothing.\n\nAgain.',
      );
    });

    test('has a failure of the app, and the match goes on', () async {
      var isBroken = false;
      final cubit = open(
        engine: _BrokenEngine(
          catalog,
          (actor, _) => isBroken && actor == .p1
              ? throw StateError('no such card')
              : null,
        ),
      );
      await cubit.startSoloBot(playerDeck: red, seed: 7);
      await play(cubit, 4);
      isBroken = true;
      final before = cubit.localReplayRecord!.actions.length;
      await play(cubit, 1);
      expect(cubit.localReplayRecord!.actions, hasLength(before));
      expect((cubit.state as TableActive).errorBanner, contains('report'));
      final problem = logs().loadAll().single.problems.single;
      expect(problem.kind, MatchProblemKind.crashed);
      expect(problem.text, contains('no such card'));
      isBroken = false;
      await play(cubit, 1);
      expect(cubit.localReplayRecord!.actions.length, greaterThan(before));
    });

    test(
      'says when the bot does what it may not, and so does the table',
      () async {
        var isBroken = false;
        final cubit = open(
          engine: _BrokenEngine(
            catalog,
            (actor, _) => isBroken && actor == .p2
                ? const EngineErr(
                    RuleError(code: .cardNotFound, message: 'Not in hand.'),
                  )
                : null,
          ),
        );
        await cubit.startSoloBot(playerDeck: red, seed: 7);
        await play(cubit, 4);
        isBroken = true;
        while ((cubit.state as TableActive).errorBanner == null) {
          await play(cubit, 1);
        }
        expect(
          (cubit.state as TableActive).errorBanner,
          contains('cannot go on'),
        );
        expect(
          logs().loadAll().single.problems.last.kind,
          MatchProblemKind.botRefused,
        );
      },
    );
  });

  test(
    'a bot that fails at once does not leave the player without a word',
    () async {
      final cubit = open(
        engine: _BrokenEngine(
          catalog,
          (actor, _) => actor == .p2 ? throw StateError('broken') : null,
        ),
      );
      // Finds a deal in which the bot begins.
      for (var seed = 1; ; seed++) {
        await cubit.startSoloBot(playerDeck: red, seed: seed);
        if ((cubit.state as TableActive).errorBanner case final banner?) {
          expect(banner, contains('cannot go on'));
          break;
        }
      }
      expect(cubit.matchLog()!.problems.single.kind, MatchProblemKind.crashed);
    },
  );

  group('MatchLogStore', () {
    late MatchRecord log;

    setUp(() async {
      final cubit = open();
      await cubit.startSoloBot(playerDeck: red, seed: 7);
      await play(cubit, 5);
      log = cubit.matchLog()!;
      logs().forgetAll();
      expect(storage.texts.keys.where((k) => k.contains('log')), isEmpty);
    });

    MatchRecord called(String id) =>
        MatchRecord.fromJson({...log.toJson(), 'id': id});

    test('lets the oldest go when there are too many', () {
      final store = MatchLogStore(storage, maxLogs: 2);
      ['a', 'b', 'a', 'c'].map(called).forEach(store.save);
      expect(store.ids, ['a', 'c']);
      expect(store.load('b'), isNull);
      final one = storage.texts['match_log.a']!.length;
      MatchLogStore(storage, maxLength: one * 2).save(called('d'));
      expect(store.ids, ['c', 'd']);
    });

    test('makes room for its list, too', () {
      logs().save(called('a'));
      final tight = _TightStorage(storage, listsRefused: 1);
      MatchLogStore(tight).save(called('b'));
      expect(logs().ids, ['b']);
      expect(logs().load('b'), isNotNull);
      expect(storage.texts, isNot(contains('match_log.a')));

      MatchLogStore(_TightStorage(storage, listsRefused: 9)).save(called('c'));
      expect(storage.texts.keys.where((k) => k.contains('log')), isEmpty);
    });

    test('goes without a log if the device is full, or it is damaged', () {
      final store = logs()..save(called('a'));
      storage.isFull = true;
      store.save(called('b'));
      expect(store.load('b'), isNull);
      expect(storage.texts, isNot(contains('match_log.b')));
      storage.isFull = false;
      store.save(called('c'));
      storage.texts['match_log.c'] = '{';
      expect(store.loadAll(), isEmpty);
      storage.texts['match_logs'] = '[';
      expect(store.ids, isEmpty);
      store.save(called('d'));
      expect(store.ids, ['d']);
    });

    MatchRecord begun(String id, int at) =>
        MatchRecord.fromJson({...log.toJson(), 'id': id, 'startedAt': at});

    test('takes newer ones from another device in place of older ones', () {
      MatchRecord at(int time) => begun('$time-m', time);
      final store = MatchLogStore(storage, maxLogs: 3);
      [20, 30, 50].map(at).forEach(store.save);
      final results = store.results();
      expect(store.take(at(10)), isFalse);
      expect(store.ids, ['20-m', '30-m', '50-m']);
      expect(store.take(at(40)), isTrue);
      expect(store.take(at(40)), isTrue);
      expect(store.ids, ['30-m', '40-m', '50-m']);
      expect(store.load('20-m'), isNull);
      expect(store.load('40-m')!.startedAt, 40);
      expect(store.results(), hasLength(results.length));
      storage.isFull = true;
      expect(store.take(at(60)), isFalse);
      expect(store.load('60-m'), isNull);
    });

    test('gets logs from elsewhere, and lets none go for them', () {
      final store = MatchLogStore(storage, maxLogs: 4)
        ..save(begun('b', 2))
        ..save(begun('d', 4));
      final result = store.restore([
        for (final (i, id) in ['a', 'b', 'c', 'd', 'e'].indexed)
          begun(id, i + 1),
      ]);
      expect(result, (added: 2, known: 2, noRoom: 1));
      // By time, so that the next match takes the place of the oldest one.
      expect(store.ids, ['b', 'c', 'd', 'e']);
      expect(store.load('e')!.startedAt, 5);
      expect(storage.texts, isNot(contains('match_log.a')));
      expect(store.restore([begun('e', 5)]), (added: 0, known: 1, noRoom: 0));
    });

    test('says when there is no room for logs from elsewhere', () {
      logs().save(begun('a', 1));
      final one = storage.texts['match_log.a']!.length;
      final before = {...storage.texts};
      const none = (added: 0, known: 0, noRoom: 1);
      final small = MatchLogStore(storage, maxLength: one * 3 ~/ 2);
      expect(small.restore([begun('b', 2)]), none);
      final tight = MatchLogStore(_TightStorage(storage, listsRefused: 1));
      expect(tight.restore([begun('b', 2)]), none);
      storage.isFull = true;
      expect(logs().restore([begun('b', 2)]), none);
      expect(storage.texts, before);
    });

    test('replaces only a log that is gone, not one it cannot read', () {
      logs()
        ..save(begun('a', 1))
        ..save(begun('b', 2));
      storage.texts['match_log.b'] = 'newer';
      final again = [begun('b', 2)];
      expect(logs().restore(again), (added: 0, known: 1, noRoom: 0));
      expect(storage.texts['match_log.b'], 'newer');
      storage.remove('match_log.b');
      expect(logs().restore(again), (added: 1, known: 0, noRoom: 0));
      expect(logs().ids, ['a', 'b']);
      expect(logs().load('b'), isNotNull);
    });
  });

  group('the results of matches against the bot', () {
    MatchRecord finished(String id, {String mode = 'soloBot'}) => MatchRecord(
      id: id,
      mode: mode,
      p1Handle: 'Ann',
      p2Handle: 'Bot',
      startedAt: 1,
      cards: '',
      record: ReplayRecord(
        matchId: id,
        packVersion: '1',
        seed: 1,
        p1Deck: red,
        p2Deck: red,
        actions: const [],
      ),
      steps: const [],
      result: const MatchResult(winner: .p1, reason: null, turns: 1),
    );
    List<String> kept(MatchLogStore store) => [
      for (final result in store.results()) result.id,
    ];

    test('come from a match that was played to its end, once', () async {
      final cubit = open();
      await cubit.startSoloBot(playerDeck: red, seed: 7);
      await play(cubit, 6);
      expect(logs().results(), isEmpty);
      await play(cubit, 400);
      final result = logs().results().single;
      final log = logs().loadAll().single;
      expect(result.id, log.id);
      expect(result.won, log.result!.winner == PlayerSeat.p1);
      expect(result.deckName, red.name);
      expect(result.wentFirst, isNotNull);
      // A note saves the log once more.
      cubit.matchLog(note: 'Odd.');
      expect(logs().results(), hasLength(1));
    });

    test('do not come from practice', () async {
      final cubit = open();
      await cubit.startGoldfish(playerDeck: red, seed: 7);
      await cubit.submitAction(const ConcedeAction());
      expect(logs().loadAll().single.result, isNotNull);
      expect(logs().results(), isEmpty);
    });

    test('stay when the log is gone, and go when the player signs out', () {
      final store = MatchLogStore(storage, maxLogs: 2);
      for (final id in ['a', 'b', 'c', 'd']) {
        store.save(finished(id));
      }
      expect(store.ids, ['c', 'd']);
      expect(kept(store), ['a', 'b', 'c', 'd']);
      store.forgetAll();
      expect(store.results(), isEmpty);
      expect(storage.texts, isEmpty);
    });

    test('begin with those of the logs from before', () {
      final store = MatchLogStore(storage, maxLogs: 2);
      ['a', 'b'].map(finished).forEach(store.save);
      storage.remove('match_results');
      expect(kept(store), ['a', 'b']);
      // Another mode, but the log of a goes for it.
      store.save(finished('v', mode: 'voyage'));
      expect(store.ids, ['b', 'v']);
      expect(kept(store), ['a', 'b']);
    });

    test('survive damage as far as the logs know them', () {
      final store = MatchLogStore(storage);
      ['a', 'b'].map(finished).forEach(store.save);
      storage.write('match_results', '[{"id": 3}]');
      expect(kept(store), ['a', 'b']);
      store.save(finished('c'));
      expect(kept(store), ['a', 'b', 'c']);
    });

    test('are repaired before a log goes, whatever is saved', () {
      final store = MatchLogStore(storage, maxLogs: 2);
      for (final next in [finished('v', mode: 'voyage'), finished('b')]) {
        store.forgetAll();
        ['a', 'b'].map(finished).forEach(store.save);
        storage.write('match_results', 'damaged');
        store.save(next);
        storage.remove('match_log.a');
        expect(kept(store), ['a', 'b'], reason: next.id);
      }
    });

    test('do not take all logs with them if there is never room', () {
      final store = MatchLogStore(storage);
      final ids = [for (var i = 0; i < 12; i++) 'm$i'];
      ids.map(finished).forEach(store.save);
      MatchLogStore(_FullStorage(storage, refused: 1000)).save(finished('new'));
      expect(store.ids, [...ids.skip(5), 'new']);
    });

    test('are limited in number', () {
      final store = MatchLogStore(storage, maxLogs: 1)..save(finished('0'));
      final one = store.results().single.toJson();
      storage.write(
        'match_results',
        jsonEncode([
          for (var i = 0; i < PlayedResult.maxCount; i++) {...one, 'id': '$i'},
        ]),
      );
      store.save(finished('new'));
      final all = kept(store);
      expect(all, hasLength(PlayedResult.maxCount));
      expect((all.first, all.last), ('1', 'new'));
    });

    test('take the room of old logs if the device is full', () {
      final store = MatchLogStore(storage);
      ['a', 'b'].map(finished).forEach(store.save);
      MatchLogStore(_FullStorage(storage, refused: 1)).save(finished('c'));
      expect(kept(store), ['a', 'b', 'c']);
      expect(store.ids, ['b', 'c']);
    });

    PlayedResult ended(String id, int at) => .fromJson({
      ...PlayedResult.of(finished('x'))!.toJson(),
      'id': id,
      'startedAt': at,
    });

    test('come from elsewhere, too, and none goes for them', () {
      final store = logs()..restoreResults([ended('b', 2), ended('d', 4)]);
      final others = [
        for (final (i, id) in ['a', 'b', 'c', 'c'].indexed) ended(id, i + 1),
      ];
      expect(store.restoreResults(others), (added: 2, leftOut: 0));
      // By time, so that the oldest one is the first to go later.
      expect(kept(store), ['a', 'b', 'c', 'd']);
      final before = {...storage.texts};
      expect(store.restoreResults(others), (added: 0, leftOut: 0));
      expect(
        MatchLogStore(_FullStorage(storage, refused: 1))
            .restoreResults([ended('e', 5)]),
        (added: 0, leftOut: 1),
      );
      expect(storage.texts, before);

      store.restoreResults([
        for (var i = 4; i < PlayedResult.maxCount - 1; i++) ended('$i', i),
      ]);
      expect(store.restoreResults([ended('old', 0), ended('new', 5000)]), (
        added: 1,
        leftOut: 1,
      ));
      final all = kept(store);
      expect((all.length, all.first, all.last), (1000, 'a', 'new'));
    });

    test('from elsewhere join those that only the logs know', () {
      final store = logs()..save(finished('a'));
      storage.remove('match_results');
      store.restoreResults([ended('b', 1)]);
      expect(kept(store), unorderedEquals(['a', 'b']));
    });

    test('from elsewhere leave a list alone that cannot be read', () {
      final store = logs()..save(finished('a'));
      storage.write('match_results', 'newer');
      expect(store.restoreResults([ended('b', 1)]), (added: 0, leftOut: 1));
      expect(storage.read('match_results'), 'newer');
    });

    test('still know that a match has ended when its log is gone', () async {
      final cubit = open();
      Future<String> begin() async {
        await cubit.startSoloBot(playerDeck: red, seed: 7, matchId: 'mine');
        await play(cubit, 1);
        return logs().logOf(cubit.localReplayRecord!)!.id;
      }

      final first = await begin();
      expect(logs().hasEnded(first), isFalse);
      await cubit.concede();
      expect(logs().hasEnded(first), isTrue);
      storage.remove('match_logs');
      expect(logs().hasEnded(first), isTrue);
      // The same match once more is another one.
      expect(logs().hasEnded(await begin()), isFalse);
    });
  });
}
