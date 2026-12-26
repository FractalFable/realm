import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

import '../sample_session.dart';
import 'pump_staff_app.dart';

void main() {
  Future<void> signIn(WidgetTester tester, FakeAuthRepository staff) async {
    staff.session = ana;
    await enter(tester, 'email', 'ana@example.com');
    await enter(tester, 'password', goodPassword);
    await submit(tester);
  }

  testWidgets('lets staff in after signing in', (tester) async {
    final staff = FakeAuthRepository(name: 'Ana');
    await pumpStaffApp(tester, staff);
    expect(find.text('Example Venue'), findsOneWidget);
    expect(find.text('Orders'), findsNothing);
    await signIn(tester, staff);
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    final (method, request) = staff.calls[1]; // After looking for a session.
    expect(method, 'signIn');
    expect(request, {'email': 'ana@example.com', 'password': goodPassword});
  });

  testWidgets('says what is missing without asking the server', (tester) async {
    final staff = FakeAuthRepository();
    await pumpStaffApp(tester, staff);
    await submit(tester);
    expect(
      find.text('Enter a valid email address, without letters such as č or ž.'),
      findsOneWidget,
    );
    expect(find.text('Enter your password.'), findsOneWidget);
    expect(staff.calls.map((call) => call.$1), ['resume']);
  });

  testWidgets('explains a refusal until the person types', (tester) async {
    final staff = FakeAuthRepository();
    staff.errors['signIn'] = [
      wrongLogin,
      ApiError(code: .rateLimited, message: 'Slow down.'),
      offline,
      ApiError(code: .notFound, message: 'No route.'),
    ];
    await pumpStaffApp(tester, staff);
    for (final text in [
      'The email or the password is wrong.',
      'Too many attempts. Try again in a few minutes.',
      'We could not reach the server. Try again.',
      'This server has no accounts, because it has no database.',
    ]) {
      await signIn(tester, staff);
      expect(find.text(text), findsOneWidget);
    }
    await enter(tester, 'password', 'x');
    await tester.pump();
    expect(byKey('tavern_auth_error'), findsNothing);
    await signIn(tester, staff);
    expect(find.text('Orders'), findsOneWidget);
  });

  testWidgets('works again if the browser kept no cookie', (tester) async {
    final staff = FakeAuthRepository();
    staff.errors['myProfile'] = [wrongLogin];
    await pumpStaffApp(tester, staff);
    await signIn(tester, staff);
    expect(find.textContaining('You were signed out.'), findsOneWidget);
    await signIn(tester, staff);
    expect(find.text('Orders'), findsOneWidget);
  });

  testWidgets('can retry when the server is gone', (tester) async {
    final staff = FakeAuthRepository(session: ana);
    staff.errors['resume'] = [offline];
    await pumpStaffApp(tester, staff);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'tavern_auth_retry_button');
    expect(find.text('Orders'), findsOneWidget);
  });

  testWidgets('hides everything after the idle time, also a dialog', (
    tester,
  ) async {
    var now = DateTime.utc(2030);
    void wait(int minutes) => now = now.add(Duration(minutes: minutes));
    await pumpStaffApp(
      tester,
      FakeAuthRepository(session: ana),
      clock: () => now,
    );
    await tap(tester, 'tavern_auth_change_password_button');
    // Touches and keys in the dialog count.
    wait(29);
    await tester.tap(find.text('Change password'));
    wait(29);
    await tester.sendKeyEvent(LogicalKeyboardKey.shiftLeft);
    wait(29);
    await tester.pump(const Duration(seconds: 15));
    expect(byKey('tavern_auth_change_password_dialog'), findsOneWidget);
    wait(1);
    await tester.pump(const Duration(seconds: 15));
    await tester.pumpAndSettle();
    expect(byKey('tavern_auth_change_password_dialog'), findsNothing);
    expect(find.text('Orders'), findsNothing);
    expect(byKey('tavern_auth_email_field'), findsOneWidget);
  });

  testWidgets('starts anew for the next person', (tester) async {
    final staff = FakeAuthRepository(session: ana);
    final session = await pumpStaffApp(
      tester,
      staff,
      home: const AuthGate(
        heading: Text('Example Venue'),
        child: RealmPage(child: RealmTextField()),
      ),
      pages: {'/orders': (_) => const Text('Orders')},
    );
    await tester.enterText(find.byType(RealmTextField), 'Table 4');
    tester.state<NavigatorState>(find.byType(Navigator)).pushNamed('/orders');
    await tester.pumpAndSettle();
    expect(find.text('Orders'), findsOneWidget);
    // The same person again changes nothing.
    await session.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Orders'), findsOneWidget);

    staff.session = boss;
    await session.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Orders'), findsNothing);
    expect(find.byType(RealmTextField), findsOneWidget);
    expect(find.text('Table 4'), findsNothing);
  });

  testWidgets('an address further into the app opens after loading', (
    tester,
  ) async {
    for (final session in [ana, null]) {
      await tester.pumpWidget(const SizedBox());
      await pumpStaffApp(
        tester,
        FakeAuthRepository(session: session)
          ..delay = Future.delayed(const Duration(seconds: 1)),
        pages: {'/orders/4': (_) => const Text('Order 4')},
        initialRoute: '/orders/4',
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      final isSignedIn = session != null;
      expect(find.text('Order 4'), isSignedIn ? findsOneWidget : findsNothing);
      expect(
        byKey('tavern_auth_email_field'),
        isSignedIn ? findsNothing : findsOneWidget,
      );
    }
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpStaffApp(tester, FakeAuthRepository());
    expect(find.text('Prijava'), findsNWidgets(2));
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 480)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      final staff = FakeAuthRepository(name: 'Ana Marija ' * 7);
      await pumpStaffApp(
        tester,
        staff,
        brightness: brightness,
        seed: seed,
        size: size,
      );
      await submit(tester); // Shows both errors.
      await expectAccessible(tester);
      await signIn(tester, staff);
      await expectAccessible(tester);
      semantics.dispose();
    });
  }
}
