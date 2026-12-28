import 'dart:async';

import 'package:corsair_auth_ui/corsair_auth_ui.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:realm_ui/testing.dart';

const _old = 'harbor-lantern-compass';
const _new = 'quiet-anchor-meadow-7';
const _session = SessionDto(
  accountId: 'acc-1',
  email: 'captain@example.com',
  role: .member,
  idleMinutes: 60,
);
const _profile = PlayerProfileDto(
  accountId: 'acc-1',
  handle: 'Navigator',
  avatarSeed: 2,
  mmrCasual: 1145,
  mmrRanked: 1310,
  wins: 18,
  losses: 7,
);

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  late FakePlayerAuthRepository repo;
  late PlayerAuthCubit cubit;
  var left = 0;
  setUp(() {
    left = 0;
    repo = FakePlayerAuthRepository(session: _session, profile: _profile);
  });

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(390, 844),
    double textScale = 1,
    Brightness brightness = .light,
    int seed = 0xFF1B4965,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    cubit = PlayerAuthCubit(repo);
    addTearDown(cubit.close);
    await cubit.bootstrap();
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: RealmApp(
          key: UniqueKey(),
          title: 'Example',
          branding: AppBranding(name: 'Example', primaryColorArgb: seed),
          brightness: brightness,
          home: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget resetScreen() =>
      CorsairResetPasswordScreen(token: 'token-1', onDone: () => left++);

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(_key(key));
    await tester.tap(_key(key));
    await tester.pumpAndSettle();
  }

  Future<void> save(
    WidgetTester tester, {
    String? current,
    String? next,
  }) async {
    if (current != null) {
      await tester.enterText(_key('corsair_password_current_field'), current);
    }
    await tester.enterText(_key('corsair_password_new_field'), next ?? _new);
    await tap(tester, 'corsair_password_submit_button');
  }

  int calls(String method) =>
      repo.calls.where((call) => call.$1 == method).length;

  Future<void> openForm(WidgetTester tester) async {
    await pump(tester, const CorsairProfileScreen());
    await tap(tester, 'corsair_profile_change_password_button');
  }

  final network = ApiError(code: .networkError, message: 'Gone.');

  group('changing a password in the profile', () {
    testWidgets('closes the form and says so', (tester) async {
      await openForm(tester);
      await save(tester, current: _old);
      expect(calls('changePassword'), 1);
      expect(_key('corsair_password_changed'), findsOneWidget);
      expect(_key('corsair_password_new_field'), findsNothing);

      await tap(tester, 'corsair_profile_change_password_button');
      expect(find.text(_new), findsNothing);
      expect(_key('corsair_password_changed'), findsNothing);
      await tap(tester, 'corsair_password_cancel_button');
      expect(_key('corsair_password_new_field'), findsNothing);
      expect(calls('changePassword'), 1);
    });

    testWidgets('checks the new one before sending it', (tester) async {
      await openForm(tester);
      await save(tester, next: 'short');
      expect(find.text('Enter your current password.'), findsOneWidget);
      expect(find.textContaining('at least 12'), findsOneWidget);
      await save(tester, current: _old, next: _session.email);
      expect(find.text('Choose a less common password.'), findsOneWidget);
      expect(calls('changePassword'), 0);
    });

    testWidgets('shows refusals where they belong', (tester) async {
      repo.errors['changePassword'] = [
        ApiError(
          code: .validationFailed,
          message: 'Wrong.',
          fieldErrors: const {'currentPassword': 'wrong'},
        ),
        ApiError(
          code: .validationFailed,
          message: 'Weak.',
          fieldErrors: const {'newPassword': 'tooCommon'},
        ),
        network,
      ];
      await openForm(tester);
      await save(tester, current: 'something else');
      expect(find.text('This is not your current password.'), findsOneWidget);
      await save(tester, current: _old);
      expect(find.text('This is not your current password.'), findsNothing);
      expect(find.text('Choose a less common password.'), findsOneWidget);
      await save(tester);
      expect(find.textContaining('did not confirm'), findsOneWidget);
      await save(tester);
      expect(_key('corsair_password_changed'), findsOneWidget);
    });

    testWidgets('the end of the session closes the page', (tester) async {
      repo.errors['changePassword'] = [
        ApiError(code: .unauthorized, message: 'Please sign in.'),
      ];
      await openForm(tester);
      await save(tester, current: _old);
      expect(cubit.state, isA<PlayerAuthSignedOut>());
      expect(_key('corsair_password_new_field'), findsNothing);
    });

    testWidgets('sends once, however often it is tapped', (tester) async {
      await openForm(tester);
      final answer = Completer<void>();
      repo.delay = answer.future;
      await tester.enterText(_key('corsair_password_current_field'), _old);
      await tester.enterText(_key('corsair_password_new_field'), _new);
      final button = _key('corsair_password_submit_button');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.tap(button);
      await tester.pump();
      await tester.tap(button);
      answer.complete();
      await tester.pumpAndSettle();
      expect(calls('changePassword'), 1);
    });
  });

  group('a link for a new password', () {
    setUp(() => repo.session = null);

    testWidgets('signs in and leaves the page once', (tester) async {
      await pump(tester, resetScreen());
      await save(tester);
      expect(cubit.state, isA<PlayerAuthSignedIn>());
      expect(left, 1);
      expect(_key('corsair_reset_sign_out_button'), findsNothing);
    });

    testWidgets('says when it has ended, or nobody answers', (tester) async {
      repo.errors['resetPassword'] = [
        network,
        ApiError(code: .notFound, message: 'Ended.'),
      ];
      await pump(tester, resetScreen());
      await save(tester);
      expect(find.textContaining('did not confirm'), findsOneWidget);
      await save(tester);
      expect(find.textContaining('no longer works'), findsOneWidget);
      expect(left, 0);
      await tap(tester, 'corsair_password_cancel_button');
      expect(left, 1);
    });

    testWidgets('leaves for signing in if the profile does not come', (
      tester,
    ) async {
      repo.errors['loadProfile'] = [network];
      await pump(tester, resetScreen());
      await save(tester);
      expect(left, 1);
      expect((cubit.state as PlayerAuthSignedOut).errorMessage, 'Gone.');
    });

    testWidgets('asks somebody who is signed in to sign out', (tester) async {
      repo.session = _session;
      await pump(tester, resetScreen());
      expect(find.textContaining('Navigator'), findsWidgets);
      expect(_key('corsair_password_new_field'), findsNothing);
      repo.errors['signOut'] = [network];
      await tap(tester, 'corsair_reset_sign_out_button');
      expect(find.text('Gone.'), findsOneWidget);
      await tap(tester, 'corsair_reset_sign_out_button');
      await save(tester);
      expect(left, 1);
    });
  });

  testWidgets('signing in tells whom to ask about a forgotten password', (
    tester,
  ) async {
    repo.session = null;
    await pump(tester, const CorsairSignInScreen());
    await tap(tester, 'corsair_auth_forgot_button');
    expect(find.textContaining('whoever runs this server'), findsOneWidget);
    await tap(tester, 'corsair_auth_mode_register');
    expect(_key('corsair_auth_forgot_note'), findsNothing);
    expect(_key('corsair_auth_forgot_button'), findsNothing);
  });

  for (final (name, size, textScale) in [
    ('small phone', const Size(320, 568), 1.0),
    ('phone held sideways, large text', const Size(568, 320), 2.0),
    ('phone', const Size(390, 844), 1.0),
    ('full HD', const Size(1920, 1080), 1.0),
  ]) {
    testWidgets('everything fits and can be reached: $name', (tester) async {
      Future<void> check() async {
        expect(tester.takeException(), isNull);
        for (final guideline in [
          textContrastGuideline,
          androidTapTargetGuideline,
          iOSTapTargetGuideline,
          labeledTapTargetGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline));
        }
        expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      }

      for (final (brightness, seed) in [
        (Brightness.light, 0xFF1B4965),
        (Brightness.dark, 0xFF7B2CBF),
      ]) {
        Future<void> show(Widget screen) => pump(
          tester,
          screen,
          size: size,
          textScale: textScale,
          brightness: brightness,
          seed: seed,
        );
        repo.session = _session;
        await show(const CorsairProfileScreen());
        await tap(tester, 'corsair_profile_change_password_button');
        repo.errors['changePassword'] = [network];
        await save(tester, current: _old);
        await check();
        await show(resetScreen());
        await check();
        repo.session = null;
        repo.errors['resetPassword'] = [
          ApiError(code: .notFound, message: 'Ended.'),
        ];
        await show(resetScreen());
        await save(tester);
        await check();
        await show(const CorsairSignInScreen());
        await tap(tester, 'corsair_auth_forgot_button');
        await check();
      }
    });
  }
}
