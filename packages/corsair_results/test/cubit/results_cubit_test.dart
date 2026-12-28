import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_results/corsair_results.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

PlayedResult _result(String id, int startedAt, {String mode = 'soloBot'}) =>
    PlayedResult(
      id: id,
      mode: mode,
      startedAt: startedAt,
      deckName: 'Deck',
      leaderId: 'EX01-001',
      opponentLeaderId: 'EX01-002',
      wentFirst: true,
      won: true,
    );

TypeMatcher<T> _has<T extends ResultsState>(List<String> ids) =>
    isA<T>().having(
      (state) => [for (final result in state.results) result.id],
      'results',
      ids,
    );

void main() {
  FakeResultRepository repository({bool isSignedIn = true}) =>
      FakeResultRepository(
        onDevice: () => [_result('old', 1), _result('new', 3)],
        onlineResults: isSignedIn ? [_result('online', 2, mode: 'room')] : null,
      );

  blocTest<ResultsCubit, ResultsState>(
    'shows those on the device first, and then all by their time',
    build: () => ResultsCubit(repository()),
    act: (cubit) => cubit.load(),
    expect: () => [
      _has<ResultsLoading>(['new', 'old']),
      _has<ResultsReady>(['new', 'online', 'old']),
    ],
  );

  blocTest<ResultsCubit, ResultsState>(
    'does not ask the server when nobody is signed in',
    build: () => ResultsCubit(repository(isSignedIn: false)),
    act: (cubit) => cubit.load(),
    expect: () => [
      _has<ResultsReady>(['new', 'old'])
          .having((s) => s.isSignedIn, 'isSignedIn', isFalse),
    ],
  );

  final failing = repository();
  blocTest<ResultsCubit, ResultsState>(
    'says that the online ones are missing, and gets them later',
    build: () => ResultsCubit(failing),
    act: (cubit) async {
      failing.error = ApiError(code: .networkError, message: 'Offline.');
      await cubit.load();
      failing.error = ApiError(code: .unauthorized, message: 'No session.');
      await cubit.load();
      failing.error = null;
      await cubit.load();
    },
    expect: () => [
      isA<ResultsLoading>(),
      _has<ResultsIncomplete>(['new', 'old'])
          .having((s) => s.message, 'message', 'Offline.'),
      isA<ResultsLoading>(),
      isA<ResultsIncomplete>().having(
        (state) => state.message,
        'message',
        contains('Sign in again'),
      ),
      isA<ResultsLoading>(),
      _has<ResultsReady>(['new', 'online', 'old']),
    ],
  );

  test('signs in again if the server was gone', () async {
    final repo = repository(isSignedIn: false)..isServerGone = true;
    var isBack = false;
    final cubit = ResultsCubit(
      repo,
      reconnect: () async {
        if (isBack) {
          repo
            ..isServerGone = false
            ..onlineResults = [_result('online', 2, mode: 'room')];
        }
      },
    );
    addTearDown(cubit.close);
    await cubit.load();
    expect(cubit.state, _has<ResultsIncomplete>(['new', 'old']));
    await cubit.retry();
    expect(cubit.state, _has<ResultsIncomplete>(['new', 'old']));
    isBack = true;
    await cubit.retry();
    expect(cubit.state, _has<ResultsReady>(['new', 'online', 'old']));
  });

  test('drops an answer that comes late or after the end', () async {
    final repo = repository();
    final slow = Completer<void>();
    repo.delay = slow.future;
    final cubit = ResultsCubit(repo);
    final first = cubit.load();
    repo
      ..delay = null
      ..onlineResults = [];
    await cubit.load();
    slow.complete();
    await first;
    expect(cubit.state, _has<ResultsReady>(['new', 'old']));

    final never = Completer<void>();
    repo.delay = never.future;
    final last = cubit.load();
    await cubit.close();
    never.complete();
    await last;
  });
}
