import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_staff_admin/tavern_staff_admin.dart';

import '../sample_staff.dart';

Finder _key(String name) => find.byKey(ValueKey('tavern_staff_admin_$name'));

void main() {
  late FakeStaffRepository repository;
  late int ownNameChanges;
  late int idleLimitChanges;
  setUp(() {
    ownNameChanges = 0;
    idleLimitChanges = 0;
    repository = FakeStaffRepository([boss, ana, bor]);
  });

  Future<void> pump(
    WidgetTester tester, {
    Brightness brightness = .light,
    int seed = 0xFF6B2D5C,
    Size size = const Size(390, 844),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final cubit = StaffListCubit(repository, onRefused: () {});
    addTearDown(cubit.close);
    unawaited(cubit.load());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRealmTheme(
          AppBranding(name: 'Example Venue', primaryColorArgb: seed),
          brightness: brightness,
        ),
        home: Scaffold(
          body: BlocProvider.value(
            value: cubit,
            child: StaffAdminScreen(
              ownId: boss.accountId,
              inviteLink: (token) => Uri.parse('https://example.com/#/$token'),
              onOwnNameChanged: () => ownNameChanges++,
              onIdleLimitChanged: () => idleLimitChanges++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(_key(name));
    await tester.pumpAndSettle();
    await tester.tap(_key(name));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String id, String action) async {
    await tap(tester, 'menu_$id');
    await tap(tester, action);
  }

  Future<void> fillIn(
    WidgetTester tester, {
    String email = 'dan@example.com',
  }) async {
    await tester.enterText(_key('name_field'), 'Dan');
    await tester.enterText(_key('email_field'), email);
    await tap(tester, 'save_button');
  }

  StaffMemberDto person(String id) =>
      repository.members.firstWhere((member) => member.accountId == id);

  testWidgets('lists everyone, with what is special about them', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('boss@example.com · You · Admin'), findsOneWidget);
    expect(find.text('Ana'), findsOneWidget);
    expect(find.text('bor@example.com\nCannot sign in'), findsOneWidget);
  });

  testWidgets('adds someone and shows their link once', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final data = call.arguments as Map<Object?, Object?>;
          copied = data['text'] as String?;
        }
        return null;
      },
    );
    await pump(tester);
    await tap(tester, 'add_button');
    await tap(tester, 'role_switch');
    await fillIn(tester);
    expect(find.text('Invite link: Dan'), findsOneWidget);
    expect(find.text('https://example.com/#/token-1'), findsOneWidget);
    expect(_key('qr_code'), findsOneWidget);
    await tap(tester, 'copy_button');
    expect(copied, 'https://example.com/#/token-1');
    expect(find.text('The link is copied.'), findsOneWidget);
    // A stray tap must not lose the link.
    await tester.tapAt(const Offset(5, 5));
    await tester.binding.handlePopRoute(); // The back button.
    await tester.pumpAndSettle();
    expect(_key('invite_dialog'), findsOneWidget);
    await tap(tester, 'invite_done_button');
    expect(find.text('Dan · Admin'), findsOneWidget);
    expect(find.textContaining('token-1'), findsNothing);
  });

  testWidgets('says what is wrong with a new person', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tap(tester, 'save_button');
    expect(find.text('Enter a name of up to 80 characters.'), findsOneWidget);
    expect(find.textContaining('Enter a valid email address'), findsOneWidget);
    repository.errors.addAll([emailTaken, offline]);
    await fillIn(tester);
    expect(find.text('Someone has this address already.'), findsOneWidget);
    // The first error went to adding, the second to fetching the list again.
    repository.errors.add(offline);
    await fillIn(tester, email: 'dan2@example.com');
    expect(find.textContaining('could not reach'), findsOneWidget);
    expect(repository.members, hasLength(3));
    await tap(tester, 'cancel_button');
    expect(_key('add_dialog'), findsNothing);
  });

  testWidgets('cannot be closed while someone is being added', (tester) async {
    await pump(tester);
    await tap(tester, 'add_button');
    await tester.enterText(_key('name_field'), 'Dan');
    await tester.enterText(_key('email_field'), 'dan@example.com');
    final late = Completer<void>();
    repository.delay = late.future;
    await tester.tap(_key('save_button'));
    await tester.pump();
    await tester.tap(_key('cancel_button'));
    await tester.tapAt(const Offset(5, 5));
    await tester.pump(const Duration(seconds: 1));
    expect(_key('add_dialog'), findsOneWidget);
    late.complete();
    await tester.pumpAndSettle();
    expect(_key('invite_dialog'), findsOneWidget);
  });

  testWidgets('waits for a new link, and makes only one', (tester) async {
    await pump(tester);
    await choose(tester, 'a1', 'newLink');
    final late = Completer<void>();
    repository.delay = late.future;
    await tester.tap(_key('confirm_button'));
    await tester.tap(_key('confirm_button')); // Before the next frame.
    await tester.pump();
    await tester.tap(_key('confirm_button'));
    await tester.tap(_key('cancel_button'));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(_key('confirm_dialog'), findsOneWidget);
    late.complete();
    await tester.pumpAndSettle();
    expect(repository.invites, 1);
    expect(find.text('https://example.com/#/token-1'), findsOneWidget);
  });

  testWidgets('leaves the page alone if its dialog was closed', (tester) async {
    await pump(tester);
    await choose(tester, 'a1', 'newLink');
    final late = Completer<void>();
    repository.delay = late.future;
    await tester.tap(_key('confirm_button'));
    await tester.pump();
    // What happens when the session ends.
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .popUntil((route) => route.isFirst);
    await tester.pump();
    late.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ana'), findsOneWidget);
  });

  testWidgets('changes people after asking', (tester) async {
    await pump(tester);
    await choose(tester, 'a1', 'makeAdmin');
    await tap(tester, 'cancel_button');
    expect(person('a1').role, AccountRole.member);
    await choose(tester, 'a1', 'makeAdmin');
    await tap(tester, 'confirm_button');
    expect(find.text('Ana · Admin'), findsOneWidget);
    await choose(tester, 'a1', 'makeMember');
    await tap(tester, 'confirm_button');
    expect(person('a1').role, AccountRole.member);

    await choose(tester, 'a1', 'disable');
    await tap(tester, 'confirm_button');
    expect(person('a1').status, StaffStatus.disabled);
    await choose(tester, 'a1', 'enable');
    expect(person('a1').status, StaffStatus.active);

    await choose(tester, 'a1', 'newLink');
    expect(find.textContaining('their password stop working'), findsOneWidget);
    await tap(tester, 'confirm_button');
    expect(find.text('Invite link: Ana'), findsOneWidget);
    await tap(tester, 'invite_done_button');
    expect(find.textContaining('Has not opened the invite'), findsOneWidget);
  });

  testWidgets('admins can only rename themselves', (tester) async {
    await pump(tester);
    await tap(tester, 'menu_b1');
    for (final action in ['makeMember', 'newLink', 'disable']) {
      expect(_key(action), findsNothing);
    }
    await tap(tester, 'rename');
    await tester.enterText(_key('name_field'), ' ');
    await tap(tester, 'save_button');
    expect(find.text('Enter a name of up to 80 characters.'), findsOneWidget);
    await tester.enterText(_key('name_field'), 'Boss');
    await tap(tester, 'save_button');
    expect(find.text('Boss · You · Admin'), findsOneWidget);
    expect(ownNameChanges, 1);
    await choose(tester, 'a1', 'rename');
    await tester.enterText(_key('name_field'), 'Ana N.');
    await tap(tester, 'save_button');
    expect(find.text('Ana N.'), findsOneWidget);
    expect(ownNameChanges, 1);
  });

  testWidgets('says why a change failed', (tester) async {
    await pump(tester);
    repository.errors.add(ApiError(code: .conflict, message: 'Last admin.'));
    await choose(tester, 'a1', 'disable');
    await tap(tester, 'confirm_button');
    expect(find.text('Someone else has to be an admin first.'), findsOneWidget);
    // Another admin was faster.
    repository.errors.add(ApiError(code: .conflict, message: 'Disabled.'));
    await choose(tester, 'a1', 'newLink');
    await tap(tester, 'confirm_button');
    expect(find.textContaining('This has changed meanwhile'), findsOneWidget);
    // The app asks for the password then, which says enough.
    repository.errors.add(notConfirmed);
    await choose(tester, 'c1', 'enable');
    expect(find.textContaining('Something went wrong'), findsNothing);
  });

  testWidgets('sets the idle limit', (tester) async {
    repository.idleMinutes = 45; // Not among the usual choices.
    await pump(tester);
    await tap(tester, 'idle_menu');
    expect(find.text('45 min'), findsWidgets);
    await tester.tap(find.text('10 min').last);
    await tester.pumpAndSettle();
    expect(repository.idleMinutes, 10);
    expect(find.text('10 min'), findsOneWidget);
    expect(idleLimitChanges, 1);

    repository.errors.add(ApiError(code: .conflict, message: 'Oops.'));
    await tap(tester, 'idle_menu');
    await tester.tap(find.text('5 min').last);
    await tester.pumpAndSettle();
    expect(idleLimitChanges, 1);
  });

  testWidgets('can retry', (tester) async {
    repository.errors.add(offline);
    await pump(tester);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(find.text('Ana'), findsOneWidget);
  });

  testWidgets('speaks Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pump(tester);
    expect(find.text('Osebje'), findsOneWidget);
  });

  for (final (brightness, seed, size) in const [
    (Brightness.light, 0xFF6B2D5C, Size(390, 844)),
    (Brightness.dark, 0xFF1B5E20, Size(1280, 800)),
    (Brightness.dark, 0xFF6B2D5C, Size(320, 568)),
  ]) {
    testWidgets('is accessible, ${brightness.name} at $size', (tester) async {
      final semantics = tester.ensureSemantics();
      Future<void> check() async {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }

      await pump(tester, brightness: brightness, seed: seed, size: size);
      await check();
      await tap(tester, 'menu_a1');
      await check();
      await tap(tester, 'newLink');
      await check();
      await tap(tester, 'confirm_button');
      await check();
      await tap(tester, 'invite_done_button');
      await tap(tester, 'add_button');
      await tap(tester, 'save_button'); // Shows both errors.
      await check();
      semantics.dispose();
    });
  }
}
