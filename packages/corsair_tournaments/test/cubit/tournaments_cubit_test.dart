import 'dart:async';

import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:corsair_tournaments/corsair_tournaments.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../tournaments.dart';

void main() {
  late FakeTournamentRepository repository;
  late StreamController<void> changes;
  late List<String> opened;
  late TournamentsCubit cubit;

  setUp(() {
    changes = StreamController.broadcast();
    opened = [];
    repository = FakeTournamentRepository(isSignedIn: true)
      ..changes = changes.stream;
    cubit = TournamentsCubit(repository, onGameStarted: opened.add);
  });

  tearDown(() async {
    await cubit.close();
    await changes.close();
  });

  TournamentsReady ready() => cubit.state as TournamentsReady;
  Future<void> settle() => Future.delayed(Duration.zero);
  ApiError error(ApiErrorCode code) => ApiError(code: code, message: 'No.');

  test('says who has to sign in, and when the server is gone', () async {
    repository.isSignedIn = false;
    await cubit.load();
    expect(cubit.state, isA<TournamentsSignedOut>());

    repository.isServerGone = true;
    await cubit.load();
    expect(cubit.state, isA<TournamentsFailure>());
    expect(repository.calls, isEmpty);
  });

  test('tries to sign in again after the server was gone', () async {
    await cubit.close();
    cubit = TournamentsCubit(
      repository
        ..isSignedIn = false
        ..isServerGone = true,
      reconnect: () async => repository.isSignedIn = true,
    );
    await cubit.load();
    await cubit.retry();
    expect(cubit.state, isA<TournamentsReady>());
  });

  test('keeps what it shows when a later answer fails', () async {
    repository.tournaments = [signUp()];
    await cubit.load();
    repository.error = error(.serviceUnavailable);
    await cubit.refresh();
    expect(ready().mine!.tournament.id, 'cup');

    await cubit.load();
    expect(cubit.state, isA<TournamentsFailure>());
    repository.error = null;
    await cubit.retry();
    expect(ready().mine, isNotNull);
  });

  test('opens the match for which the player was ready, once', () async {
    repository.tournaments = [running()];
    await cubit.load();
    expect(cubit.isPlaying, isTrue);

    repository.tournaments = [
      running(then: (now) => playing(now, 0, matchId: 'first')),
    ];
    changes.add(null);
    await settle();
    await cubit.refresh();
    expect(opened, ['first']);
    expect(cubit.tournamentOf('first'), 'cup');
    expect(cubit.tournamentOf('other'), isNull);
  });

  test('does not pull the player into a match from before', () async {
    repository.tournaments = [
      running(then: (now) => playing(now, 0, matchId: 'first')),
    ];
    await cubit.load();
    expect(opened, isEmpty);
    expect(cubit.tournamentOf('first'), 'cup');
  });

  test('an answer for who was signed in before does not count', () async {
    final answer = Completer<ApiResult<TournamentDto>>();
    repository
      ..tournaments = [signUp(me: null, isHost: false)]
      ..onAct = (_, _) => answer.future;
    await cubit.load();
    unawaited(cubit.join('cup', deckId: 'mine'));
    await settle();
    expect(ready().isBusy, isTrue);

    repository.isSignedIn = false;
    await cubit.load();
    answer.complete(Ok(signUp()));
    await settle();
    expect(cubit.state, isA<TournamentsSignedOut>());
  });

  test('one thing at a time', () async {
    final answer = Completer<ApiResult<TournamentDto>>();
    repository
      ..tournaments = [signUp()]
      ..onAct = (_, _) => answer.future;
    await cubit.load();
    unawaited(cubit.start('cup'));
    unawaited(cubit.cancel('cup'));
    await settle();
    answer.complete(Ok(running()));
    await settle();
    expect(repository.calls, contains('StartTournament'));
    expect(repository.calls, isNot(contains('CancelTournament')));
  });

  test('a lost answer is no problem when it has happened', () async {
    repository
      ..tournaments = [running()]
      ..onAct = (_, act) async {
        repository.tournaments = [running(then: (now) => readied(now, 0))];
        return Err(error(.serviceUnavailable));
      };
    await cubit.load();
    await cubit.setReady(ready().mine!.tournament);
    expect(ready().problem, isNull);
    expect(ready().isBusy, isFalse);
    expect(ready().mine!.tournament.myPairing!.ready, {0});

    repository.onAct = (_, _) async => Err(error(.conflict));
    await cubit.leave('cup');
    expect(ready().problem, 'No.');
    expect(ready().isBusy, isFalse);

    // It does not follow the player to another page.
    cubit.watch('cup');
    await settle();
    expect(ready().problem, isNull);
    cubit.unwatch('cup');
  });

  test('knows that a lost sign-up or tournament has arrived', () async {
    repository
      ..tournaments = [signUp(me: null, isHost: false)]
      ..onAct = (_, _) async {
        repository.tournaments = [signUp(me: 2, isHost: false)];
        return Err(error(.serviceUnavailable));
      };
    cubit.watch('cup');
    await cubit.load();
    await cubit.join('cup', deckId: 'mine');
    expect(ready().problem, isNull);
    // Whether another deck has arrived, nobody can say.
    await cubit.join('cup', deckId: 'other');
    expect(ready().problem, 'No.');
    cubit.unwatch('cup');

    repository.tournaments = [];
    await cubit.load();
    repository.onAct = (_, _) async {
      repository.tournaments = [signUp()];
      return Err(error(.serviceUnavailable));
    };
    const request = CreateTournamentRequest(
      name: ' Friday Night ',
      deckId: 'mine',
    );
    expect(await cubit.create(request), 'cup');
    expect(ready().problem, isNull);
    // This one was there before.
    expect(await cubit.create(request), isNull);
    expect(ready().problem, 'No.');
  });

  test('somebody who was taken out before the start is gone', () async {
    repository
      ..tournaments = [signUp()]
      ..onAct = (_, _) async {
        repository.tournaments = [running(count: 3)];
        return Err(error(.serviceUnavailable));
      };
    await cubit.load();
    await cubit.remove('cup', 3);
    expect(ready().problem, isNull);
  });

  test('goes on after something breaks', () async {
    await cubit.close();
    cubit = TournamentsCubit(
      repository..tournaments = [signUp()],
      onGameStarted: (_) => throw StateError('No page.'),
    );
    await cubit.load();
    repository.onAct = (_, _) async => throw StateError('Broken.');
    await cubit.leave('cup');
    expect(ready().isBusy, isFalse);
    expect(ready().problem, isNotNull);

    repository.tournaments = [running(then: (now) => playing(now, 0))];
    await cubit.refresh();
    repository.tournaments = [];
    await cubit.refresh();
    expect(ready().mine, isNull);
  });

  test('knows the tournament of a match of others', () async {
    repository.tournaments = [
      running(me: null, then: (now) => playing(now, 0, matchId: 'theirs')),
    ];
    cubit.watch('cup');
    await cubit.load();
    expect(cubit.tournamentOf('theirs'), 'cup');
    expect(opened, isEmpty);
    cubit.unwatch('cup');
  });

  test('says for which round and game the player is ready', () async {
    Object? sent;
    repository
      ..tournaments = [running(bracketSize: 2, round: 3)]
      ..onAct = (_, act) async {
        sent = act;
        return Ok(repository.tournaments.first);
      };
    await cubit.load();
    await cubit.setReady(ready().mine!.tournament);
    expect(
      sent,
      isA<ReadyForGame>()
          .having((act) => act.round, 'round', 3)
          .having((act) => act.game, 'game', 1)
          .having((act) => act.isReady, 'isReady', isTrue),
    );
  });

  test('shows the one on the page, and says when it is gone', () async {
    repository.tournaments = [signUp(me: null, isHost: false)];
    await cubit.load();
    cubit.watch('cup');
    await settle();
    expect(ready().tournament('cup'), isNotNull);

    repository.tournaments = [];
    await cubit.refresh();
    expect(ready().tournament('cup'), isNull);
    expect(ready().missingId, 'cup');
    cubit
      ..unwatch('cup')
      ..watch('other');
    expect(ready().missingId, isNot('other'));
    cubit.unwatch('other');
  });

  test('asks again while a tournament goes on, and only then', () {
    fakeAsync((async) {
      repository.tournaments = [signUp()];
      final cubit = TournamentsCubit(repository);
      unawaited(cubit.load());
      async.elapse(const Duration(minutes: 1));
      expect(repository.calls, ['list']);

      repository.tournaments = [running()];
      unawaited(cubit.refresh());
      async.elapse(const Duration(minutes: 1));
      expect(repository.calls.length, inInclusiveRange(5, 7));

      final count = repository.calls.length;
      unawaited(cubit.close());
      async.elapse(const Duration(minutes: 1));
      expect(repository.calls, hasLength(count));
    });
  });

  test('asks again after a failure, until it knows', () {
    fakeAsync((async) {
      repository
        ..tournaments = [running()]
        ..error = error(.serviceUnavailable);
      final cubit = TournamentsCubit(repository);
      unawaited(cubit.load());
      async.elapse(const Duration(seconds: 1));
      expect(cubit.state, isA<TournamentsFailure>());
      repository.error = null;
      async.elapse(TournamentsCubit.askInterval);
      expect(cubit.isPlaying, isTrue);
      unawaited(cubit.close());
    });
  });

  test('the time to get ready goes by the clock of the server', () {
    // The clock of this device is an hour ahead.
    final at = serverTime.add(const Duration(hours: 1));
    final seen = SeenTournament(tournament: running(), at: at);
    final pairing = seen.tournament.myPairing!;
    expect(
      seen.timeToGetReady(pairing, at.add(const Duration(minutes: 1))),
      TournamentRules.timeToGetReady - const Duration(minutes: 1),
    );
    expect(
      seen.timeToGetReady(pairing, at.add(const Duration(hours: 1))),
      Duration.zero,
    );
  });
}
