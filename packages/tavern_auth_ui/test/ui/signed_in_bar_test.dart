import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';

import '../sample_session.dart';
import 'pump_staff_app.dart';

void main() {
  testWidgets('signs out with one tap', (tester) async {
    await pumpStaffApp(tester, FakeAuthRepository(session: ana));
    await tap(tester, 'tavern_auth_sign_out_button');
    expect(find.text('Orders'), findsNothing);
    expect(byKey('tavern_auth_email_field'), findsOneWidget);
    expect(find.textContaining('You were signed out'), findsNothing);
  });

  testWidgets('says so if signing out fails', (tester) async {
    final staff = FakeAuthRepository(session: ana, name: 'Ana');
    staff.errors['signOut'] = [offline];
    await pumpStaffApp(tester, staff);
    await tap(tester, 'tavern_auth_sign_out_button');
    expect(find.textContaining('You are still signed in'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    // No longer true once it worked.
    await tap(tester, 'tavern_auth_sign_out_button');
    expect(find.textContaining('You are still signed in'), findsNothing);
    expect(byKey('tavern_auth_email_field'), findsOneWidget);
  });

  group('changing the password', () {
    const next = 'soba z razgledom';
    Future<void> open(WidgetTester tester, FakeAuthRepository staff) async {
      await pumpStaffApp(tester, staff);
      await tap(tester, 'tavern_auth_change_password_button');
    }

    Future<void> change(WidgetTester tester, {String to = next}) async {
      await enter(tester, 'password', goodPassword);
      await enter(tester, 'newPassword', to);
      await submit(tester);
    }

    testWidgets('asks for both, and keeps the person in', (tester) async {
      final staff = FakeAuthRepository(session: ana);
      staff.errors['changePassword'] = [
        ApiError(
          code: .validationFailed,
          message: 'Wrong.',
          fieldErrors: const {'currentPassword': 'wrong'},
        ),
      ];
      await open(tester, staff);
      await change(tester);
      expect(find.text('This password is wrong.'), findsOneWidget);
      await change(tester);
      expect(byKey('tavern_auth_change_password_dialog'), findsNothing);
      expect(find.text('Your password is changed.'), findsOneWidget);
      expect(find.text('Orders'), findsOneWidget);
      final (_, request) = staff.calls.lastWhere(
        (call) => call.$1 == 'changePassword',
      );
      expect(request, {'currentPassword': goodPassword, 'newPassword': next});
    });

    testWidgets('refuses a weak one before sending it', (tester) async {
      final staff = FakeAuthRepository(session: ana);
      await open(tester, staff);
      for (final (weak, text) in [
        ('short', 'Use at least 12 characters.'),
        ('password1234', 'This password is easy to guess. Pick another one.'),
        ('ab c' * 33, 'Use at most 128 characters.'),
      ]) {
        await change(tester, to: weak);
        expect(find.text(text), findsOneWidget);
      }
      final methods = staff.calls.map((call) => call.$1);
      expect(methods, isNot(contains('changePassword')));
      await tap(tester, 'tavern_auth_cancel_button');
      expect(byKey('tavern_auth_change_password_dialog'), findsNothing);
    });

    testWidgets('ends with the session after too many tries', (tester) async {
      final staff = FakeAuthRepository(session: ana);
      staff.errors['changePassword'] = [wrongLogin];
      await open(tester, staff);
      staff.session = null;
      await change(tester);
      expect(byKey('tavern_auth_change_password_dialog'), findsNothing);
      expect(byKey('tavern_auth_email_field'), findsOneWidget);
    });

    testWidgets('goes back to signing in if the session ends just then', (
      tester,
    ) async {
      final staff = FakeAuthRepository(session: ana);
      await open(tester, staff);
      staff.errors['myProfile'] = [wrongLogin];
      await change(tester);
      expect(byKey('tavern_auth_email_field'), findsOneWidget);
      expect(byKey('tavern_auth_change_password_dialog'), findsNothing);
    });

    testWidgets('cannot be called off while the server works on it', (
      tester,
    ) async {
      final staff = FakeAuthRepository(session: ana);
      await open(tester, staff);
      await enter(tester, 'password', goodPassword);
      await enter(tester, 'newPassword', next);
      final late = Completer<void>();
      staff.delay = late.future;
      await tester.tap(byKey('tavern_auth_submit_button'));
      await tester.pump();
      await tester.tap(byKey('tavern_auth_cancel_button'));
      await tester.tapAt(const Offset(5, 5)); // Outside the dialog.
      await tester.pump(const Duration(seconds: 1));
      expect(byKey('tavern_auth_change_password_dialog'), findsOneWidget);
      late.complete();
      await tester.pumpAndSettle();
      expect(find.text('Your password is changed.'), findsOneWidget);
    });

    for (final brightness in Brightness.values) {
      testWidgets('is accessible on a small phone, ${brightness.name}', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpStaffApp(
          tester,
          FakeAuthRepository(session: ana),
          brightness: brightness,
          size: const Size(320, 568),
        );
        await tap(tester, 'tavern_auth_change_password_button');
        await expectAccessible(tester);
        semantics.dispose();
      });
    }

    testWidgets('can show what was typed', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester, FakeAuthRepository(session: ana));
      bool isHidden() => tester
          .widget<EditableText>(find.byType(EditableText).first)
          .obscureText;
      expect(isHidden(), isTrue);
      await tap(tester, 'tavern_auth_password_field_toggle');
      expect(isHidden(), isFalse);
      await expectAccessible(tester);
      semantics.dispose();
    });
  });
}
