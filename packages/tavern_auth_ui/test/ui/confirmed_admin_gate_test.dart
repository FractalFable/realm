import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

import '../sample_session.dart';
import 'pump_staff_app.dart';

void main() {
  group('the admin gate', () {
    const gate = RealmPage(child: ConfirmedAdminGate(child: Text('Accounts')));

    testWidgets('asks an admin for the password', (tester) async {
      final staff = FakeAuthRepository(session: boss);
      staff.errors['confirmPassword'] = [
        ApiError(
          code: .validationFailed,
          message: 'No.',
          fieldErrors: const {'password': 'wrong'},
        ),
      ];
      final session = await pumpStaffApp(tester, staff, home: gate);
      expect(find.text('Accounts'), findsNothing);
      await enter(tester, 'password', goodPassword);
      await submit(tester);
      expect(find.text('This password is wrong.'), findsOneWidget);
      await enter(tester, 'password', goodPassword);
      await submit(tester);
      expect(find.text('Accounts'), findsOneWidget);
      // After a while, the server no longer counts it.
      staff.session = boss;
      await session.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Accounts'), findsNothing);
    });

    testWidgets('leaves the app alone if its page is closing', (tester) async {
      final staff = FakeAuthRepository(
        session: boss.copyWith(isElevated: true),
      );
      final session = await pumpStaffApp(
        tester,
        staff,
        pages: {'/accounts': (_) => gate},
      );
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushNamed('/accounts');
      await tester.pumpAndSettle();
      expect(find.text('Accounts'), findsOneWidget);
      staff.session = ana; // Signed in from another tab.
      await session.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Accounts'), findsNothing);
      expect(find.text('Orders'), findsOneWidget);
    });

    testWidgets('asks again in front of a dialog', (tester) async {
      final confirmed = boss.copyWith(isElevated: true);
      final staff = FakeAuthRepository(session: confirmed);
      final session = await pumpStaffApp(tester, staff, home: gate);

      unawaited(
        showRealmDialog<void>(
          context: tester.element(find.text('Accounts')),
          builder: (_) => const RealmDialogFrame(child: Text('Add someone')),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add someone'), findsOneWidget);
      staff.session = boss;
      await session.refresh();
      await tester.pumpAndSettle();
      expect(find.text('Add someone'), findsNothing);
      expect(byKey('tavern_auth_password_field'), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('is accessible on a small phone, ${brightness.name}', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpStaffApp(
          tester,
          FakeAuthRepository(session: boss),
          home: gate,
          brightness: brightness,
          size: const Size(320, 480),
        );
        await expectAccessible(tester);
        semantics.dispose();
      });
    }

    testWidgets('keeps others out', (tester) async {
      final staff = FakeAuthRepository(session: ana.copyWith(isElevated: true));
      await pumpStaffApp(tester, staff, home: gate);
      expect(find.text('Accounts'), findsNothing);
      expect(find.text('Only an admin can open this.'), findsOneWidget);
    });
  });
}
