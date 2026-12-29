import 'dart:async';

import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

const _validPassword = 'harbor-lantern-compass';

const _sampleSession = SessionDto(
  accountId: 'acc-1',
  email: 'captain@example.com',
  role: .member,
  idleMinutes: 60,
);

const _sampleProfile = PlayerProfileDto(
  accountId: 'acc-1',
  handle: 'Navigator',
  avatarSeed: 2,
  mmrCasual: 1145,
  mmrRanked: 1310,
  wins: 18,
  losses: 7,
);

const _brandingSeeds = [
  (name: 'Deep Harbor', argb: 0xFF1B4965),
  (name: 'Royal Plum', argb: 0xFF7B2CBF),
];

const _layoutSizes = [
  (name: 'compact', size: Size(360, 800)),
  (name: 'expanded', size: Size(1200, 900)),
];

Future<PlayerAuthCubit> _pumpAuthScreen(
  WidgetTester tester, {
  required Widget screen,
  required FakePlayerAuthRepository repository,
  Brightness brightness = .light,
  int seedArgb = 0xFF1B4965,
  Size size = const Size(390, 844),
  bool bootstrap = true,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  final cubit = PlayerAuthCubit(repository);
  addTearDown(cubit.close);
  if (bootstrap) {
    unawaited(cubit.bootstrap());
  }

  await tester.pumpWidget(
    BlocProvider.value(
      value: cubit,
      child: RealmApp(
        title: 'Example Realm',
        branding: AppBranding(
          name: 'Example Venue',
          primaryColorArgb: seedArgb,
        ),
        brightness: brightness,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return cubit;
}

Future<void> _expectAccessible(WidgetTester tester) async {
  for (final guideline in [
    textContrastGuideline,
    androidTapTargetGuideline,
    iOSTapTargetGuideline,
    labeledTapTargetGuideline,
  ]) {
    await expectLater(tester, meetsGuideline(guideline));
  }
}

Finder _byKey(String key) => find.byKey(ValueKey(key));

Future<void> _tapKey(WidgetTester tester, String key) async {
  final finder = _byKey(key);
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  group('CorsairSignInScreen', () {
    for (final brightness in Brightness.values) {
      for (final seed in _brandingSeeds) {
        for (final layout in _layoutSizes) {
          testWidgets(
            'renders cleanly (${brightness.name}, ${seed.name}, ${layout.name})',
            (tester) async {
              final repo = FakePlayerAuthRepository();
              await _pumpAuthScreen(
                tester,
                screen: CorsairSignInScreen(onContinueSolo: () {}),
                repository: repo,
                brightness: brightness,
                seedArgb: seed.argb,
                size: layout.size,
              );

              expect(_byKey('corsair_auth_email_field'), findsOneWidget);
              expect(_byKey('corsair_auth_password_field'), findsOneWidget);
              expect(_byKey('corsair_auth_mode_sign_in'), findsOneWidget);
              expect(_byKey('corsair_auth_mode_register'), findsOneWidget);
              expect(_byKey('corsair_auth_solo_button'), findsOneWidget);
              expect(tester.takeException(), isNull);
              await _expectAccessible(tester);
            },
          );
        }
      }
    }

    testWidgets('validates email, password length, and handle before submit', (
      tester,
    ) async {
      final repo = FakePlayerAuthRepository();
      await _pumpAuthScreen(
        tester,
        screen: const CorsairSignInScreen(),
        repository: repo,
      );
      repo.calls.clear();

      await tester.enterText(_byKey('corsair_auth_email_field'), 'not-email');
      await tester.enterText(_byKey('corsair_auth_password_field'), 'short');
      await _tapKey(tester, 'corsair_auth_submit_button');

      expect(find.text('Enter a valid email address.'), findsOneWidget);
      expect(
        find.text('Password must be at least 12 characters.'),
        findsOneWidget,
      );
      expect(repo.calls, isEmpty);

      await _tapKey(tester, 'corsair_auth_mode_register');
      await tester.enterText(
        _byKey('corsair_auth_email_field'),
        'captain@example.com',
      );
      await tester.enterText(_byKey('corsair_auth_handle_field'), 'ab');
      await tester.enterText(_byKey('corsair_auth_password_field'), 'x' * 129);
      await _tapKey(tester, 'corsair_auth_submit_button');

      expect(find.text('Handle must be 3–24 characters.'), findsOneWidget);
      expect(
        find.text('Password must be at most 128 characters.'),
        findsOneWidget,
      );

      await tester.enterText(_byKey('corsair_auth_handle_field'), 'Ana!');
      await _tapKey(tester, 'corsair_auth_submit_button');
      expect(
        find.text('Use only letters, digits, spaces, _ and -.'),
        findsOneWidget,
      );
      expect(repo.calls, isEmpty);
    });

    testWidgets('signs in and registers in open mode', (tester) async {
      final repo = FakePlayerAuthRepository();
      final cubit = await _pumpAuthScreen(
        tester,
        screen: const CorsairSignInScreen(),
        repository: repo,
      );

      await _tapKey(tester, 'corsair_auth_mode_register');
      await tester.enterText(
        _byKey('corsair_auth_email_field'),
        'sailor@example.com',
      );
      await tester.enterText(
        _byKey('corsair_auth_handle_field'),
        'Špela Žižić',
      );
      await tester.enterText(
        _byKey('corsair_auth_password_field'),
        _validPassword,
      );
      await _tapKey(tester, 'corsair_auth_submit_button');

      expect(cubit.state, isA<PlayerAuthSignedIn>());
      final signedIn = cubit.state as PlayerAuthSignedIn;
      expect(signedIn.profile.handle, 'Špela Žižić');
      expect(signedIn.session.email, 'sailor@example.com');
    });

    testWidgets('asks for an invite code in inviteOnly mode', (tester) async {
      final repo = FakePlayerAuthRepository(
        config: const CorsairConfigDto(registrationMode: .inviteOnly),
      );
      await _pumpAuthScreen(
        tester,
        screen: const CorsairSignInScreen(),
        repository: repo,
      );

      expect(_byKey('corsair_auth_invite_only_note'), findsOneWidget);
      expect(_byKey('corsair_auth_invite_field'), findsNothing);
      expect(_byKey('corsair_auth_solo_button'), findsNothing);

      await _tapKey(tester, 'corsair_auth_mode_register');
      expect(_byKey('corsair_auth_invite_field'), findsOneWidget);
      await _expectAccessible(tester);
      repo.calls.clear();
      await _tapKey(tester, 'corsair_auth_submit_button');
      expect(find.text('Enter the code from your invite.'), findsOneWidget);
      expect(repo.calls, isEmpty);
    });

    testWidgets('an invite link fills in the code', (tester) async {
      final repo = FakePlayerAuthRepository(
        config: const CorsairConfigDto(registrationMode: .inviteOnly),
      );
      final cubit = await _pumpAuthScreen(
        tester,
        screen: const CorsairSignInScreen(inviteCode: 'code-1'),
        repository: repo,
      );
      expect(find.text('code-1'), findsOneWidget);
      await tester.enterText(
        _byKey('corsair_auth_email_field'),
        'sailor@example.com',
      );
      await tester.enterText(_byKey('corsair_auth_handle_field'), 'Starboard');
      await tester.enterText(
        _byKey('corsair_auth_password_field'),
        _validPassword,
      );
      await _tapKey(tester, 'corsair_auth_submit_button');
      expect(cubit.state, isA<PlayerAuthSignedIn>());
      expect(
        repo.calls.firstWhere((call) => call.$1 == 'register').$2['inviteCode'],
        'code-1',
      );
    });

    testWidgets('invokes onContinueSolo when Play Solo Offline is tapped', (
      tester,
    ) async {
      var soloTapped = false;
      final repo = FakePlayerAuthRepository();
      await _pumpAuthScreen(
        tester,
        screen: CorsairSignInScreen(onContinueSolo: () => soloTapped = true),
        repository: repo,
      );

      await _tapKey(tester, 'corsair_auth_solo_button');
      expect(soloTapped, isTrue);
    });

    testWidgets('displays error banner when sign-in fails', (tester) async {
      final repo = FakePlayerAuthRepository();
      repo.errors['signIn'] = [
        ApiError(code: .unauthorized, message: 'Incorrect email or password.'),
      ];
      await _pumpAuthScreen(
        tester,
        screen: const CorsairSignInScreen(),
        repository: repo,
      );

      await tester.enterText(
        _byKey('corsair_auth_email_field'),
        'captain@example.com',
      );
      await tester.enterText(
        _byKey('corsair_auth_password_field'),
        _validPassword,
      );
      await _tapKey(tester, 'corsair_auth_submit_button');

      expect(_byKey('corsair_auth_error_banner'), findsOneWidget);
      expect(find.text('Incorrect email or password.'), findsOneWidget);
    });
  });

  group('CorsairProfileScreen', () {
    for (final brightness in Brightness.values) {
      for (final seed in _brandingSeeds) {
        for (final layout in _layoutSizes) {
          testWidgets(
            'renders cleanly (${brightness.name}, ${seed.name}, ${layout.name})',
            (tester) async {
              final repo = FakePlayerAuthRepository(
                session: _sampleSession,
                profile: _sampleProfile,
              );
              await _pumpAuthScreen(
                tester,
                screen: const CorsairProfileScreen(),
                repository: repo,
                brightness: brightness,
                seedArgb: seed.argb,
                size: layout.size,
              );

              expect(find.text('Navigator'), findsWidgets);
              expect(find.text('1145'), findsOneWidget);
              expect(find.text('1310'), findsOneWidget);
              expect(find.text('18W – 7L'), findsOneWidget);
              expect(_byKey('corsair_profile_avatar_badge'), findsOneWidget);
              expect(_byKey('corsair_profile_sign_out_button'), findsOneWidget);
              expect(tester.takeException(), isNull);
              await _expectAccessible(tester);
            },
          );
        }
      }
    }

    testWidgets('updates handle and avatar seed and shows confirmation', (
      tester,
    ) async {
      final repo = FakePlayerAuthRepository(
        session: _sampleSession,
        profile: _sampleProfile,
      );
      final cubit = await _pumpAuthScreen(
        tester,
        screen: const CorsairProfileScreen(),
        repository: repo,
      );

      await tester.enterText(
        _byKey('corsair_profile_handle_field'),
        'FirstMate',
      );
      await _tapKey(tester, 'corsair_profile_avatar_seed_5');
      await _tapKey(tester, 'corsair_profile_save_button');

      expect(_byKey('corsair_profile_success_banner'), findsOneWidget);
      expect(find.text('Profile updated.'), findsOneWidget);
      final signedIn = cubit.state as PlayerAuthSignedIn;
      expect(signedIn.profile.handle, 'FirstMate');
      expect(signedIn.profile.avatarSeed, 5);
    });

    testWidgets('shows error banner when profile save fails', (tester) async {
      final repo = FakePlayerAuthRepository(
        session: _sampleSession,
        profile: _sampleProfile,
      );
      repo.errors['updateProfile'] = [
        ApiError(code: .conflict, message: 'Handle is already in use.'),
      ];
      await _pumpAuthScreen(
        tester,
        screen: const CorsairProfileScreen(),
        repository: repo,
      );

      await tester.enterText(
        _byKey('corsair_profile_handle_field'),
        'Duplicate',
      );
      await _tapKey(tester, 'corsair_profile_save_button');

      expect(_byKey('corsair_profile_error_banner'), findsOneWidget);
      expect(find.text('Handle is already in use.'), findsOneWidget);
    });

    testWidgets('one-tap sign out returns to signed-out state', (tester) async {
      final repo = FakePlayerAuthRepository(
        session: _sampleSession,
        profile: _sampleProfile,
      );
      final cubit = await _pumpAuthScreen(
        tester,
        screen: const CorsairProfileScreen(),
        repository: repo,
      );

      await _tapKey(tester, 'corsair_profile_sign_out_button');

      expect(cubit.state, isA<PlayerAuthSignedOut>());
      expect(_byKey('corsair_profile_signed_out'), findsOneWidget);
    });
  });
}
