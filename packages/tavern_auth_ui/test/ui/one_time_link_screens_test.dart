import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

import '../sample_session.dart';
import 'pump_staff_app.dart';

void main() {
  final ended = ApiError(code: .notFound, message: 'This link has ended.');
  ApiError refusal(String reason) => ApiError(
    code: .validationFailed,
    message: 'No.',
    fieldErrors: {'password': reason},
  );

  testWidgets('the setup link creates the admin', (tester) async {
    final staff = FakeAuthRepository();
    staff.errors['completeSetup'] = [ended];
    var isDone = false;
    final session = await pumpStaffApp(
      tester,
      staff,
      home: SetupScreen(token: 'secret', onDone: () => isDone = true),
    );
    await enter(tester, 'email', 'boss@example.com');
    await enter(tester, 'newPassword', 'boss@example.com');
    await submit(tester);
    expect(find.textContaining('easy to guess'), findsOneWidget);
    await enter(tester, 'newPassword', goodPassword);
    await submit(tester);
    expect(find.textContaining('This link has expired'), findsOneWidget);
    expect(isDone, isFalse);
    staff.session = boss;
    await submit(tester);
    expect(isDone, isTrue);
    expect(session.state, isA<SignedIn>());
    final (_, request) = staff.calls[1]; // After looking for a session.
    expect(request, {
      'token': 'secret',
      'email': 'boss@example.com',
      'password': goodPassword,
    });
  });

  testWidgets('the invite link asks only for a password', (tester) async {
    final staff = FakeAuthRepository();
    // The server knows the email too, which is no good password either.
    staff.errors['acceptInvite'] = [ended, refusal('tooCommon')];
    var isDone = false;
    await pumpStaffApp(
      tester,
      staff,
      home: InviteScreen(token: 'secret', onDone: () => isDone = true),
    );
    expect(byKey('tavern_auth_email_field'), findsNothing);
    await enter(tester, 'newPassword', goodPassword);
    await submit(tester);
    expect(find.textContaining('This link has expired'), findsOneWidget);
    await submit(tester);
    expect(find.textContaining('easy to guess'), findsOneWidget);
    staff.session = ana;
    await enter(tester, 'newPassword', 'soba z razgledom');
    await submit(tester);
    expect(isDone, isTrue);
  });

  testWidgets('follows the server, also when the form is gone', (tester) async {
    final staff = FakeAuthRepository(session: ana);
    final late = Completer<void>();
    final screen = ValueNotifier<Widget>(
      InviteScreen(token: 'secret', onDone: () {}),
    );
    addTearDown(screen.dispose);
    final session = await pumpStaffApp(
      tester,
      staff,
      home: ValueListenableBuilder(
        valueListenable: screen,
        builder: (_, child, _) => child,
      ),
    );
    await enter(tester, 'newPassword', goodPassword);
    staff
      ..delay = late.future
      ..session = boss;
    await tester.tap(byKey('tavern_auth_submit_button'));
    await tester.pump();
    screen.value = const SizedBox();
    await tester.pump();
    late.complete();
    await tester.pumpAndSettle();
    expect((session.state as SignedIn).session, boss);
  });

  testWidgets('a session that ended is noticed', (tester) async {
    final staff = FakeAuthRepository(session: ana);
    staff.errors['acceptInvite'] = [wrongLogin];
    final session = await pumpStaffApp(
      tester,
      staff,
      home: InviteScreen(token: 'secret', onDone: () {}),
    );
    staff.session = null;
    await enter(tester, 'newPassword', goodPassword);
    await submit(tester);
    expect(session.state, const SignedOut(hasEnded: true));
  });

  testWidgets('works again if the session ended at once', (tester) async {
    final staff = FakeAuthRepository(session: ana);
    var done = 0;
    final session = await pumpStaffApp(
      tester,
      staff,
      home: InviteScreen(token: 'secret', onDone: () => done++),
    );
    staff.errors['myProfile'] = [wrongLogin];
    await enter(tester, 'newPassword', goodPassword);
    await submit(tester);
    expect(session.state, const SignedOut(hasEnded: true));
    await submit(tester);
    expect(session.state, isA<SignedIn>());
    expect(done, 2);
  });

  testWidgets('speaks Slovenian, and the keyboard leads through it', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpStaffApp(
      tester,
      FakeAuthRepository(),
      home: SetupScreen(token: 'secret', onDone: () {}),
    );
    expect(find.text('Ustvarite skrbniški račun'), findsOneWidget);
    await enter(tester, 'email', 'žan@example.com');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pump();
    tester.testTextInput.enterText('kratko');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('veljaven e-naslov'), findsOneWidget);
    expect(find.text('Geslo naj ima vsaj 12 znakov.'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpStaffApp(
        tester,
        FakeAuthRepository(),
        home: SetupScreen(token: 'secret', onDone: () {}),
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await submit(tester); // Shows both errors.
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
