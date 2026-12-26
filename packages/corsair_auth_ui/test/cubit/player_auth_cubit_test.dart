import 'package:bloc_test/bloc_test.dart';
import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';

const _openConfig = CorsairConfigDto(registrationMode: .open);
const _inviteOnlyConfig = CorsairConfigDto(registrationMode: .inviteOnly);

const _sampleSession = SessionDto(
  accountId: 'acc-1',
  email: 'captain@example.com',
  role: .member,
  idleMinutes: 60,
);

const _sampleProfile = PlayerProfileDto(
  accountId: 'acc-1',
  handle: 'Navigator',
  avatarSeed: 3,
  mmrCasual: 1120,
  mmrRanked: 1280,
  wins: 14,
  losses: 6,
);

const _validPassword = 'harbor-lantern-compass';

void main() {
  group('PlayerAuthCubit', () {
    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'bootstrap loads open config and emits signed-out when no session exists',
      build: () => PlayerAuthCubit(FakePlayerAuthRepository()),
      act: (cubit) => cubit.bootstrap(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthLoading(),
        PlayerAuthSignedOut(config: _openConfig),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'bootstrap resumes active session and loads profile',
      build: () => PlayerAuthCubit(
        FakePlayerAuthRepository(
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ),
      act: (cubit) => cubit.bootstrap(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthLoading(),
        PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'resume signs in once the server answers, and else changes nothing',
      build: () {
        final repo = FakePlayerAuthRepository(
          session: _sampleSession,
          profile: _sampleProfile,
        );
        final offline = ApiError(code: .networkError, message: 'Offline.');
        repo.errors['resumeSession'] = [offline];
        repo.errors['loadProfile'] = [offline];
        return PlayerAuthCubit(repo);
      },
      seed: () => const PlayerAuthSignedOut(config: _openConfig),
      act: (cubit) async {
        await cubit.resume();
        await cubit.resume();
        await cubit.resume();
        await cubit.resume();
      },
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'bootstrap falls back to inviteOnly config on loadConfig failure',
      build: () {
        final repo = FakePlayerAuthRepository();
        repo.errors['loadConfig'] = [
          ApiError(code: .networkError, message: 'Server unreachable.'),
        ];
        return PlayerAuthCubit(repo);
      },
      act: (cubit) => cubit.bootstrap(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthLoading(),
        PlayerAuthSignedOut(
          config: _inviteOnlyConfig,
          errorMessage: 'Server unreachable.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'bootstrap surfaces error when resumeSession fails',
      build: () {
        final repo = FakePlayerAuthRepository();
        repo.errors['resumeSession'] = [
          ApiError(code: .serviceUnavailable, message: 'Try again shortly.'),
        ];
        return PlayerAuthCubit(repo);
      },
      act: (cubit) => cubit.bootstrap(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthLoading(),
        PlayerAuthSignedOut(
          config: _openConfig,
          errorMessage: 'Try again shortly.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'bootstrap returns to signed-out when loadProfile fails after resume',
      build: () {
        final repo = FakePlayerAuthRepository(session: _sampleSession);
        repo.errors['loadProfile'] = [
          ApiError(code: .unauthorized, message: 'Session expired.'),
        ];
        return PlayerAuthCubit(repo);
      },
      act: (cubit) => cubit.bootstrap(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthLoading(),
        PlayerAuthSignedOut(
          config: _openConfig,
          errorMessage: 'Session expired.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'signIn signs in and loads profile',
      build: () => PlayerAuthCubit(
        FakePlayerAuthRepository(
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ),
      seed: () => const PlayerAuthSignedOut(config: _openConfig),
      act: (cubit) => cubit.signIn(
        email: '  CAPTAIN@EXAMPLE.COM ',
        password: _validPassword,
      ),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedOut(config: _openConfig, busy: true),
        PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'signIn emits error message on authentication failure',
      build: () {
        final repo = FakePlayerAuthRepository();
        repo.errors['signIn'] = [
          ApiError(code: .unauthorized, message: 'Invalid credentials.'),
        ];
        return PlayerAuthCubit(repo);
      },
      seed: () => const PlayerAuthSignedOut(config: _openConfig),
      act: (cubit) =>
          cubit.signIn(email: 'captain@example.com', password: _validPassword),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedOut(config: _openConfig, busy: true),
        PlayerAuthSignedOut(
          config: _openConfig,
          errorMessage: 'Invalid credentials.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'register creates account and loads profile in open mode',
      build: () => PlayerAuthCubit(FakePlayerAuthRepository()),
      seed: () => const PlayerAuthSignedOut(config: _openConfig),
      act: (cubit) => cubit.register(
        email: 'rookie@example.com',
        password: _validPassword,
        handle: '  Quartermaster  ',
      ),
      expect: () => <Object>[
        const PlayerAuthSignedOut(config: _openConfig, busy: true),
        isA<PlayerAuthSignedIn>()
            .having((s) => s.session.email, 'email', 'rookie@example.com')
            .having((s) => s.profile.handle, 'handle', 'Quartermaster')
            .having((s) => s.config, 'config', _openConfig),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'register without an invite code emits error in inviteOnly mode',
      build: () {
        final repo = FakePlayerAuthRepository(config: _inviteOnlyConfig);
        return PlayerAuthCubit(repo);
      },
      seed: () => const PlayerAuthSignedOut(config: _inviteOnlyConfig),
      act: (cubit) => cubit.register(
        email: 'rookie@example.com',
        password: _validPassword,
        handle: 'Quartermaster',
      ),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedOut(
          config: _inviteOnlyConfig,
          errorMessage:
              'You need an invite to create an account on this server.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'register surfaces server conflict errors',
      build: () {
        final repo = FakePlayerAuthRepository();
        repo.errors['register'] = [
          ApiError(code: .conflict, message: 'Email already registered.'),
        ];
        return PlayerAuthCubit(repo);
      },
      seed: () => const PlayerAuthSignedOut(config: _openConfig),
      act: (cubit) => cubit.register(
        email: 'captain@example.com',
        password: _validPassword,
        handle: 'Navigator',
      ),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedOut(config: _openConfig, busy: true),
        PlayerAuthSignedOut(
          config: _openConfig,
          errorMessage: 'Email already registered.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'updateProfile saves updated handle and avatar seed',
      build: () => PlayerAuthCubit(
        FakePlayerAuthRepository(
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ),
      seed: () => const PlayerAuthSignedIn(
        config: _openConfig,
        session: _sampleSession,
        profile: _sampleProfile,
      ),
      act: (cubit) => cubit.updateProfile(handle: '  Helmsman ', avatarSeed: 5),
      expect: () => <PlayerAuthState>[
        const PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
          savingProfile: true,
        ),
        const PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: PlayerProfileDto(
            accountId: 'acc-1',
            handle: 'Helmsman',
            avatarSeed: 5,
            mmrCasual: 1120,
            mmrRanked: 1280,
            wins: 14,
            losses: 6,
          ),
          successMessage: 'Profile updated.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'updateProfile keeps existing profile and shows error on failure',
      build: () {
        final repo = FakePlayerAuthRepository(
          session: _sampleSession,
          profile: _sampleProfile,
        );
        repo.errors['updateProfile'] = [
          ApiError(code: .validationFailed, message: 'Handle already taken.'),
        ];
        return PlayerAuthCubit(repo);
      },
      seed: () => const PlayerAuthSignedIn(
        config: _openConfig,
        session: _sampleSession,
        profile: _sampleProfile,
      ),
      act: (cubit) => cubit.updateProfile(handle: 'TakenName', avatarSeed: 2),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
          savingProfile: true,
        ),
        PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
          errorMessage: 'Handle already taken.',
        ),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'signOut transitions to signed-out preserving server config',
      build: () => PlayerAuthCubit(
        FakePlayerAuthRepository(
          config: _inviteOnlyConfig,
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      ),
      seed: () => const PlayerAuthSignedIn(
        config: _inviteOnlyConfig,
        session: _sampleSession,
        profile: _sampleProfile,
      ),
      act: (cubit) => cubit.signOut(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedOut(config: _inviteOnlyConfig),
      ],
    );

    blocTest<PlayerAuthCubit, PlayerAuthState>(
      'signOut stays signed-in with error if server sign-out fails',
      build: () {
        final repo = FakePlayerAuthRepository(
          session: _sampleSession,
          profile: _sampleProfile,
        );
        repo.errors['signOut'] = [
          ApiError(code: .networkError, message: 'Offline.'),
        ];
        return PlayerAuthCubit(repo);
      },
      seed: () => const PlayerAuthSignedIn(
        config: _openConfig,
        session: _sampleSession,
        profile: _sampleProfile,
      ),
      act: (cubit) => cubit.signOut(),
      expect: () => const <PlayerAuthState>[
        PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
          errorMessage: 'Offline.',
        ),
      ],
    );

    test('register without an invite code never calls repository', () async {
      final repo = FakePlayerAuthRepository(config: _inviteOnlyConfig);
      final cubit = PlayerAuthCubit(repo);
      addTearDown(cubit.close);

      await cubit.bootstrap();
      repo.calls.clear();

      await cubit.register(
        email: 'rookie@example.com',
        password: _validPassword,
        handle: 'Lookout',
      );
      expect(repo.calls, isEmpty);
    });

    test('register sends the invite code only in inviteOnly mode', () async {
      for (final (config, sent) in [
        (_inviteOnlyConfig, 'code-1'),
        (_openConfig, null),
      ]) {
        final repo = FakePlayerAuthRepository(config: config);
        final cubit = PlayerAuthCubit(repo);
        addTearDown(cubit.close);
        await cubit.bootstrap();
        repo.calls.clear();
        await cubit.register(
          email: 'rookie@example.com',
          password: _validPassword,
          handle: 'Lookout',
          inviteCode: ' code-1 ',
        );
        expect(repo.calls.first.$2['inviteCode'], sent);
        expect(cubit.state, isA<PlayerAuthSignedIn>());
      }
    });

    test('FakePlayerAuthRepository never records passwords in calls', () async {
      final repo = FakePlayerAuthRepository();
      await repo.signIn(email: 'captain@example.com', password: _validPassword);
      await repo.register(
        email: 'rookie@example.com',
        password: _validPassword,
        handle: 'Lookout',
      );
      for (final (_, metadata) in repo.calls) {
        expect(metadata.containsKey('password'), isFalse);
        expect(metadata.values, isNot(contains(_validPassword)));
      }
    });

    test('PlayerAuthState value equality and hashCode', () {
      expect(const PlayerAuthLoading(), const PlayerAuthLoading());
      expect(
        const PlayerAuthLoading().hashCode,
        const PlayerAuthLoading().hashCode,
      );
      expect(
        const PlayerAuthSignedOut(config: _openConfig, errorMessage: 'Oops'),
        const PlayerAuthSignedOut(config: _openConfig, errorMessage: 'Oops'),
      );
      expect(
        const PlayerAuthSignedOut(config: _openConfig)
            .copyWith(errorMessage: 'Err'),
        const PlayerAuthSignedOut(config: _openConfig, errorMessage: 'Err'),
      );
      expect(
        const PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
          successMessage: 'Saved',
        ).copyWith(clearSuccess: true),
        const PlayerAuthSignedIn(
          config: _openConfig,
          session: _sampleSession,
          profile: _sampleProfile,
        ),
      );
    });
  });
}
