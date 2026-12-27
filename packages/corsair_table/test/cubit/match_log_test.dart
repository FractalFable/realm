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

void main() {
  late MemoryAppStorage storage;
  final catalog = buildDefaultCorsairCatalog();
  final red = buildStarterDeck(.red);

  setUp(() => storage = MemoryAppStorage());

  MatchLogStore logs() => MatchLogStore(storage);

  TableCubit open({GameEngine? engine}) {
    final cubit = TableCubit(
      catalog: catalog,
      localMatches: LocalMatchStore(storage),
      matchLogs: logs(),
      engine: engine,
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
      expect(after.problems.where((p) => p.kind.isBug), isEmpty);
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
  });
}
