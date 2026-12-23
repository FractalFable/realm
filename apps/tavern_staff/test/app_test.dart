import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_staff/src/app.dart';

final _venue = VenueBootstrap(
  branding: VenueBranding(name: 'Example Venue', primaryColorArgb: 0xFF6B2D5C),
);

FakeAuthRepository _signedIn() => FakeAuthRepository(
  session: const SessionDto(
    accountId: 'a1',
    email: 'ana@example.com',
    role: .member,
    idleMinutes: 30,
  ),
  name: 'Ana',
);

void main() {
  testWidgets('only staff who are signed in see the app', (tester) async {
    final staff = _signedIn();
    await tester.pumpWidget(
      TavernStaffApp(bootstrap: _venue, authRepository: staff),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget);
    await tester.tap(find.text('Bills'));
    await tester.tap(find.byKey(const ValueKey('tavern_auth_sign_out_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern_staff_scaffold')), findsNothing);
    expect(find.text('Example Venue'), findsOneWidget);
    expect(staff.session, isNull);
  });

  for (final (link, call) in [
    ('/setup/abc-_1', 'completeSetup'),
    ('/invite/abc-_1', 'acceptInvite'),
  ]) {
    testWidgets('opens $link, and the app after it', (tester) async {
      final staff = FakeAuthRepository();
      tester.binding.platformDispatcher.defaultRouteNameTestValue = link;
      addTearDown(
        tester.binding.platformDispatcher.clearDefaultRouteNameTestValue,
      );
      await tester.pumpWidget(
        TavernStaffApp(bootstrap: _venue, authRepository: staff),
      );
      await tester.pumpAndSettle();
      final email = find.byKey(const ValueKey('tavern_auth_email_field'));
      if (call == 'completeSetup') {
        await tester.enterText(email, 'ana@example.com');
      }
      await tester.enterText(
        find.byKey(const ValueKey('tavern_auth_newPassword_field')),
        'kava ob petih',
      );
      staff.session = _signedIn().session;
      await tester.tap(find.byKey(const ValueKey('tavern_auth_submit_button')));
      await tester.pumpAndSettle();
      final (method, request) = staff.calls[1]; // After looking for a session.
      expect(method, call);
      expect(request['token'], 'abc-_1');
      expect(find.text('Example Venue — Staff'), findsOneWidget);
    });
  }

  Future<void> openAt(
    WidgetTester tester,
    String address,
    FakeAuthRepository staff,
  ) async {
    final dispatcher = tester.binding.platformDispatcher
      ..defaultRouteNameTestValue = address;
    addTearDown(dispatcher.clearDefaultRouteNameTestValue);
    await tester.pumpWidget(
      TavernStaffApp(bootstrap: _venue, authRepository: staff),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a second link in the same tab starts anew', (tester) async {
    final staff = FakeAuthRepository();
    staff.errors['acceptInvite'] = [
      ApiError(code: .notFound, message: 'This link has ended.'),
    ];
    await openAt(tester, '/invite/old', staff);
    final password = find.byKey(
      const ValueKey('tavern_auth_newPassword_field'),
    );
    await tester.enterText(password, 'kava ob petih');
    await tester.tap(find.byKey(const ValueKey('tavern_auth_submit_button')));
    await tester.pumpAndSettle();
    final error = find.byKey(const ValueKey('tavern_auth_error'));
    expect(error, findsOneWidget);
    await tester.binding.handlePushRoute('/invite/new');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(password, findsOneWidget);
    expect(find.text('kava ob petih'), findsNothing);
  });

  for (final address in ['/nope', '/invite', '/invite/a/b']) {
    testWidgets('$address opens the app', (tester) async {
      await openAt(tester, address, _signedIn());
      expect(find.text('Example Venue — Staff'), findsOneWidget);
    });
  }

  testWidgets('renders light and dark themes with two VenueBranding seeds', (
    tester,
  ) async {
    final first = VenueBootstrap(
      branding: VenueBranding(
        name: 'Example Venue',
        primaryColorArgb: 0xFF6B2D5C,
      ),
      capabilities: const VenueCapabilities(aiAssistantEnabled: true),
    );
    final second = VenueBootstrap(
      branding: VenueBranding(
        name: 'Second Venue',
        primaryColorArgb: 0xFF1B5E20,
      ),
    );

    await tester.pumpWidget(
      TavernStaffApp(
        key: const ValueKey(1),
        bootstrap: first,
        authRepository: _signedIn(),
        themeMode: .light,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tavern_staff_scaffold')), findsOneWidget);
    expect(find.text('Example Venue — Staff'), findsOneWidget);
    final lightScheme = Theme.of(
      tester.element(find.byKey(const ValueKey('tavern_staff_scaffold'))),
    ).colorScheme;
    expect(lightScheme.brightness, Brightness.light);

    await tester.pumpWidget(
      TavernStaffApp(
        key: const ValueKey(2),
        bootstrap: second,
        authRepository: _signedIn(),
        themeMode: .dark,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Venue — Staff'), findsOneWidget);
    final darkScheme = Theme.of(
      tester.element(find.byKey(const ValueKey('tavern_staff_scaffold'))),
    ).colorScheme;
    expect(darkScheme.brightness, Brightness.dark);
    expect(darkScheme.primary, isNot(equals(lightScheme.primary)));
  });

  testWidgets('adapts between compact and expanded viewports and meets a11y', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await tester.pumpWidget(
        TavernStaffApp(
          bootstrap: _venue,
          authRepository: _signedIn(),
          themeMode: .light,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('tavern_staff_nav_bar')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('tavern_staff_rail')), findsNothing);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tavern_staff_rail')), findsOneWidget);
      expect(find.byKey(const ValueKey('tavern_staff_nav_bar')), findsNothing);

      await tester.tap(find.text('Bills'));
      await tester.pumpAndSettle();
      expect(find.text('Bills'), findsAtLeastNWidgets(2));
    } finally {
      await tester.binding.setSurfaceSize(null);
      semantics.dispose();
    }
  });
}
