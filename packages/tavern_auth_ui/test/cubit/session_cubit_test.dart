import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

import '../sample_session.dart';

void main() {
  late DateTime now;
  late FakeAuthRepository repository;
  late SessionCubit cubit;
  setUp(() {
    now = DateTime.utc(2030);
    repository = FakeAuthRepository(session: ana, name: 'Ana');
    cubit = SessionCubit(repository, clock: () => now);
    addTearDown(cubit.close);
  });
  void wait({required int minutes}) => now = now.add(.new(minutes: minutes));
  List<String> calls() => [for (final (method, _) in repository.calls) method];

  test('finds who is signed in, with their name', () async {
    final states = expectLater(
      cubit.stream,
      emitsInOrder([const SessionLoading(), const SignedIn(ana, name: 'Ana')]),
    );
    await cubit.load();
    await states;
    expect((cubit.state as SignedIn).label, 'Ana');
  });

  test('shows the email if there is no name to show', () async {
    repository.errors['myProfile'] = [offline];
    await cubit.load();
    expect((cubit.state as SignedIn).label, 'ana@example.com');
    // The next contact with the server gets the name after all.
    await cubit.refresh();
    expect((cubit.state as SignedIn).label, 'Ana');
  });

  test('believes the server if the session has just ended', () async {
    repository.errors['myProfile'] = [wrongLogin];
    await cubit.enter(ana);
    expect(cubit.state, const SignedOut(hasEnded: true));
  });

  test('two taps on sign out are one', () async {
    await cubit.load();
    repository.errors['signOut'] = [];
    final first = cubit.signOut();
    repository.errors['signOut'] = [offline];
    final second = cubit.signOut();
    expect((await first).isOk && (await second).isOk, isTrue);
    expect(cubit.state, const SignedOut());
  });

  test('tells signed out from not reachable', () async {
    repository.errors['resume'] = [offline];
    await cubit.load();
    expect(cubit.state, SessionFailure(offline));
    repository.session = null;
    await cubit.load();
    expect(cubit.state, const SignedOut());
  });

  test('signs out on the server first', () async {
    await cubit.load();
    repository.errors['signOut'] = [offline];
    expect((await cubit.signOut()).isErr, isTrue);
    expect(cubit.state, isA<SignedIn>());
    expect((await cubit.signOut()).isOk, isTrue);
    expect(cubit.state, const SignedOut());
    expect(repository.session, isNull);
  });

  test('hides the screen after the idle time', () async {
    await cubit.load();
    wait(minutes: 29);
    cubit.recordActivity();
    wait(minutes: 29);
    cubit.recordActivity();
    expect(cubit.state, isA<SignedIn>());
    repository.calls.clear();
    // The touch that wakes a tablet does not keep the session.
    wait(minutes: 30);
    cubit.recordActivity();
    expect(cubit.state, const SignedOut(hasEnded: true));
    expect(repository.calls, isEmpty); // Asking would keep the session.
  });

  test('copes with a clock that is set back', () async {
    await cubit.load();
    repository.calls.clear();
    wait(minutes: -60);
    cubit.recordActivity();
    expect(calls(), ['currentSession']);
    wait(minutes: 30);
    cubit.recordActivity();
    expect(cubit.state, const SignedOut(hasEnded: true));
  });

  test('gives the next person the whole idle time', () async {
    await cubit.load();
    wait(minutes: 29);
    repository.session = boss;
    await cubit.enter(boss);
    wait(minutes: 29);
    cubit.recordActivity();
    expect(cubit.state, isA<SignedIn>());
  });

  testWidgets('hides the screen without a touch', (tester) async {
    await cubit.load();
    wait(minutes: 29);
    await tester.pump(const Duration(seconds: 15));
    expect(cubit.state, isA<SignedIn>());
    wait(minutes: 1);
    await tester.pump(const Duration(seconds: 15));
    expect(cubit.state, const SignedOut(hasEnded: true));
  });

  test('tells the server about activity once a minute', () async {
    await cubit.load();
    repository.calls.clear();
    cubit
      ..recordActivity()
      ..recordActivity();
    expect(calls(), isEmpty);
    wait(minutes: 1);
    cubit
      ..recordActivity()
      ..recordActivity();
    expect(calls(), ['currentSession']);
  });

  test('follows the server when it asks again', () async {
    await cubit.load();
    repository.errors['currentSession'] = [offline];
    await cubit.refresh();
    expect(cubit.state, const SignedIn(ana, name: 'Ana'));
    repository.session = ana.copyWith(idleMinutes: 5);
    await cubit.refresh();
    expect(cubit.state, SignedIn(ana.copyWith(idleMinutes: 5), name: 'Ana'));
    repository.session = null;
    await cubit.refresh();
    expect(cubit.state, const SignedOut(hasEnded: true));
  });

  test('shows the new name when another tab changed the person', () async {
    await cubit.load();
    repository
      ..session = boss
      ..name = 'Boss';
    await cubit.refresh();
    expect(cubit.state, const SignedIn(boss, name: 'Boss'));
  });

  for (final nameFirst in [true, false]) {
    test('a new name keeps a newer session, name first: $nameFirst', () async {
      await cubit.load();
      final changed = ana.copyWith(idleMinutes: 5);
      final (name, session) = (Completer<void>(), Completer<void>());
      repository.delay = name.future;
      final naming = cubit.refreshName();
      repository.delay = session.future;
      final refreshing = cubit.refresh();
      repository
        ..name = 'Ana N.'
        ..session = changed;
      if (nameFirst) {
        name.complete();
        await naming;
        session.complete();
      } else {
        session.complete();
        await refreshing;
        name.complete();
      }
      await (naming, refreshing).wait;
      expect(cubit.state, SignedIn(changed, name: 'Ana N.'));
    });
  }

  test('a new name does not bring anyone back', () async {
    await cubit.load();
    final late = Completer<void>();
    repository.delay = late.future;
    final naming = cubit.refreshName();
    repository.delay = null;
    final before = repository.session;
    await cubit.signOut();
    repository.session = before; // What the server knew when it was asked.
    late.complete();
    await naming;
    expect(cubit.state, const SignedOut());
  });

  test('keeps the name if it cannot be fetched again', () async {
    await cubit.load();
    repository.errors['myProfile'] = [offline];
    await cubit.refreshName();
    expect(cubit.state, const SignedIn(ana, name: 'Ana'));
  });

  test('drops an answer that comes after signing out', () async {
    await cubit.load();
    final late = Completer<void>();
    repository.delay = late.future;
    final refresh = cubit.refresh();
    repository.delay = null;
    await cubit.signOut();
    repository.session = ana;
    late.complete();
    await refresh;
    expect(cubit.state, const SignedOut());
  });

  test('signing out wins over a form that was still on its way', () async {
    await cubit.load();
    final late = Completer<void>();
    repository.delay = late.future;
    final signOut = cubit.signOut();
    repository.delay = null;
    await cubit.enter(ana);
    late.complete();
    await signOut;
    expect(cubit.state, const SignedOut());
  });

  test('asking again does not count as activity', () async {
    repository.errors['myProfile'] = [offline];
    await cubit.load();
    wait(minutes: 29);
    await cubit.refresh();
    wait(minutes: 1);
    cubit.recordActivity();
    expect(cubit.state, const SignedOut(hasEnded: true));
  });

  for (final hasProfile in [true, false]) {
    test('asks nothing while signing out, profile: $hasProfile', () async {
      if (!hasProfile) {
        repository.errors['myProfile'] = [offline];
      }
      await cubit.load();
      final late = Completer<void>();
      repository
        ..delay = late.future
        ..calls.clear();
      final signOut = cubit.signOut();
      wait(minutes: 1);
      cubit.recordActivity();
      await cubit.refresh();
      expect(calls(), ['signOut']);
      late.complete();
      await signOut;
      expect(cubit.state, const SignedOut());
    });
  }

  test('ignores activity while nobody is signed in', () async {
    cubit.recordActivity();
    await cubit.refresh();
    expect(repository.calls, isEmpty);
  });

  test('a late answer after closing does no harm', () async {
    final late = Completer<void>();
    repository.delay = late.future;
    final load = cubit.load();
    await cubit.close();
    late.complete();
    await expectLater(load, completes);
    cubit.recordActivity();
    await cubit.refresh();
  });

  test('states compare by value', () {
    expect(SessionFailure(offline).hashCode, SessionFailure(offline).hashCode);
    expect(const SignedOut(), isNot(const SignedOut(hasEnded: true)));
    expect(
      const SignedIn(ana, name: 'A').hashCode,
      const SignedIn(ana, name: 'A').hashCode,
    );
  });
}
