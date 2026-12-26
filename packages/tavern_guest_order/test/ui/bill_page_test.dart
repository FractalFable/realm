import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  late BillCubit cubit;
  late List<Uri> pages;
  setUp(() {
    repository = FakeGuestOrderRepository()..bill = bill(380);
    pages = [];
  });

  Finder key(String name) => find.byKey(ValueKey('tavern_order_$name'));

  Future<void> pump(
    WidgetTester tester, {
    String language = 'en',
    Brightness brightness = .light,
  }) async {
    cubit = BillCubit(
      repository,
      OrderTokenStore.inMemory()..add(.random()),
      open: pages.add,
    );
    addTearDown(cubit.close);
    unawaited(cubit.refresh());
    await tester.pumpWidget(
      BlocProvider.value(
        key: UniqueKey(),
        value: cubit,
        child: RealmApp(
          title: 'Example Realm',
          branding: VenueBranding(
            name: 'Example Venue',
            primaryColorArgb: 0xFF6B2D5C,
          ),
          brightness: brightness,
          home: RealmPage(child: BillBar(languageCode: language)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  testWidgets('says that a takeaway bill is for one order', (tester) async {
    final due = bill(380).due;
    repository.bill = GuestBillDto(total: due, due: due, isTakeaway: true);
    for (final (language, text) in [
      ('en', 'for your newest order'),
      ('sl', 'za vaše zadnje naročilo'),
    ]) {
      await pump(tester, language: language);
      await tap(tester, 'bill_button');
      expect(find.textContaining(text), findsOneWidget);
    }
  });

  testWidgets('pays the bill of the table', (tester) async {
    await pump(tester);
    expect(find.text('Pay online: €3.80'), findsOneWidget);
    await tap(tester, 'bill_button');
    expect(find.text('To pay: €3.80'), findsOneWidget);
    await tap(tester, 'pay_button');
    expect(find.text('Please enter your email address.'), findsOneWidget);
    await tester.enterText(key('email_field'), 'guest@example.com');
    await tester.pumpAndSettle();
    expect(find.text('Please enter your email address.'), findsNothing);
    await tap(tester, 'pay_button');
    expect(pages, hasLength(1));

    repository.bill = bill(380, .pending);
    await cubit.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Open the payment page again'), findsOneWidget);
    repository.bill = bill(0, .paid);
    await tester.pump(cubit.interval);
    await tester.pumpAndSettle();
    expect(find.text('Your bill is paid. Thank you!'), findsOneWidget);
    expect(key('pay_button'), findsNothing);
  });

  testWidgets('says that it is paid when the staff were faster', (
    tester,
  ) async {
    repository.bill = bill(0, .pending);
    await pump(tester);
    expect(find.text('Your bill is paid. Thank you!'), findsOneWidget);
  });

  testWidgets('says why a payment did not start', (tester) async {
    await pump(tester);
    await tap(tester, 'bill_button');
    await tester.enterText(key('email_field'), 'guest@example.com');
    ApiError error(ApiErrorCode code, [Map<String, String>? fields]) =>
        ApiError(code: code, message: 'No.', fieldErrors: fields ?? const {});
    for (final (error, text) in [
      (error(.conflict, {'amount': 'due'}), 'The bill has changed.'),
      (error(.conflict, {'payment': 'pending'}), 'Somebody else'),
      (error(.rateLimited), 'You have tried several times'),
      (error(.serviceUnavailable), 'Online payment does not work'),
    ]) {
      repository.billErrors.add(error);
      await tap(tester, 'pay_button');
      expect(find.textContaining(text), findsOneWidget);
    }
    expect(pages, isEmpty);
  });

  testWidgets('screen readers hear news about a payment', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester);
    for (final (next, text) in [
      (bill(380), 'Pay online: €3.80'),
      (bill(0, .paid), 'Your bill is paid. Thank you!'),
    ]) {
      repository.bill = next;
      await cubit.refresh();
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(key('bill_button')),
        isSemantics(
          label: text,
          identifier: 'tavern_order_bill_button',
          isLiveRegion: true,
          isButton: true,
          hasTapAction: true,
        ),
      );
    }
    semantics.dispose();
  });

  testWidgets('takes no space without a bill, or after cash', (tester) async {
    for (final nothing in [null, bill(0)]) {
      repository.bill = nothing;
      await pump(tester);
      expect(key('bill_button'), findsNothing);
    }
  });

  testWidgets('is readable and accessible in every language', (tester) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final GuestLanguage(name: language) in GuestLanguage.values) {
      for (final brightness in Brightness.values) {
        repository.bill = bill(380, .failed);
        await pump(tester, language: language, brightness: brightness);
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await tap(tester, 'bill_button');
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
    }
    semantics.dispose();
  });
}
