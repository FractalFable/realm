import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/testing.dart';
import 'package:tavern_bills/src/ui/bills_strings.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';
import 'pump_bills.dart';

void main() {
  late FakeBillRepository repository;
  setUp(() {
    repository = FakeBillRepository(
      bills: [
        sampleBill(
          '1',
          orders: [
            sampleOrder(1),
            sampleOrder(2, status: .ready),
          ],
          payments: [PaymentDto(method: .card, amount: euros(1000))],
        ),
        sampleBill('2', orders: [sampleOrder(3)]),
      ],
      tables: [for (final name in '123'.split('')) sampleTable(name)],
    );
  });

  testWidgets('shows what each table has to pay, as it changes', (
    tester,
  ) async {
    await pumpBills(tester, repository);
    expect(find.text('Table 1, Terrace'), findsOneWidget);
    expect(find.text('€21.80'), findsOneWidget);
    expect(find.text('of €31.80 in all'), findsOneWidget);
    expect(find.text('2 orders'), findsOneWidget);
    expect(find.text('1 order'), findsOneWidget);
    repository
      ..bills = []
      ..sayChanged();
    await tester.pumpAndSettle();
    expect(find.textContaining('No open bills'), findsOneWidget);
  });

  testWidgets('says when it can be behind, and tries again', (tester) async {
    repository.errors.addAll([failure(.networkError), failure(.networkError)]);
    await pumpBills(tester, repository);
    expect(find.textContaining('could not reach'), findsOneWidget);
    await tap(tester, 'retry_button');
    expect(key('connection'), findsNothing);
    repository.say(const LiveLost());
    await tester.pumpAndSettle();
    expect(find.textContaining('No live connection'), findsOneWidget);
    repository.errors.add(failure(.networkError));
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(find.textContaining('may be out of date'), findsOneWidget);
    expect(find.text('Table 1, Terrace'), findsOneWidget);
  });

  testWidgets('says who pays online, and who gets money back', (tester) async {
    final bill = repository.bills.last;
    final local = noon.toLocal();
    final time =
        '${'${local.hour}'.padLeft(2, '0')}:${'${local.minute}'.padLeft(2, '0')}';
    repository
      ..bills = [paidOnline(bill)]
      ..moneyBack = [sampleMoneyBack('m1')];
    await checkEverywhere(tester, repository, () async {
      expect(find.text('A guest is paying online now'), findsOneWidget);
      expect(
        find.textContaining(
          'Table 3, Terrace, 1 Jan, $time: a guest paid €7.60 online',
        ),
        findsOneWidget,
      );
    });
    await tap(tester, 'open_2');
    expect(find.textContaining('or somebody pays twice'), findsOneWidget);
    await tap(tester, 'close_button');

    await tap(tester, 'given_back_button');
    expect(find.textContaining('does not send any money'), findsOneWidget);
    await tap(tester, 'cancel_button');
    expect(repository.moneyBack, hasLength(1));
    for (final (code, text) in [
      (ApiErrorCode.internalError, 'Something went wrong'),
      (ApiErrorCode.networkError, 'still on the list'),
    ]) {
      repository.errors.add(failure(code));
      await tap(tester, 'given_back_button');
      await tap(tester, 'confirm_button');
      expect(find.textContaining(text), findsOneWidget);
    }
    await tap(tester, 'given_back_button');
    await tap(tester, 'confirm_button');
    expect(repository.moneyBack, isEmpty);
    expect(key('money_back'), findsNothing);
  });

  testWidgets('leaves room for the bills on a low screen', (tester) async {
    repository.moneyBack = [for (var i = 0; i < 6; i++) sampleMoneyBack('m$i')];
    await pumpBills(tester, repository, size: const Size(740, 200));
    await tester.ensureVisible(key('open_2'));
    await tester.pumpAndSettle();
    expect(key('open_2').hitTestable(), findsOneWidget);
    await tester.ensureVisible(
      find.byKey(const ValueKey('money back m5'), skipOffstage: false),
    );
  });

  testWidgets('notices when the time to pay online is over', (tester) async {
    final bill = repository.bills.last;
    repository.bills = [paidOnline(bill)];
    await pumpBills(tester, repository);
    expect(key('card_paying_online'), findsOneWidget);
    repository.bills = [bill]; // No event says so.
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(key('card_paying_online'), findsNothing);
  });

  /// Takes money for a bill that a colleague then closes.
  Future<void> losePayment(WidgetTester tester) async {
    final bills = tester.element(find.byType(BillsScreen)).read<BillsCubit>();
    final before = repository.bills;
    repository.errors.add(failure(.networkError));
    await bills.pay(before.first, .cash, euros(1000));
    repository
      ..bills = [before.last]
      ..sayChanged();
    await tester.pumpAndSettle();
    repository.bills = before; // For the next run.
  }

  testWidgets('says that money is not recorded until somebody saw it', (
    tester,
  ) async {
    await pumpBills(tester, repository);
    await losePayment(tester);
    expect(
      find.textContaining('Table 1, Terrace: €10.00 in cash was not recorded'),
      findsOneWidget,
    );
    await tap(tester, 'dismiss_button');
    expect(key('lost'), findsNothing);
  });

  testWidgets('opens a bill in Slovenian', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('sl');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    expect(find.text('3 × Hišno pivo'), findsNWidgets(2));
    expect(find.text('Naročilo 2, Še ni postreženo'), findsOneWidget);
    expect(key('not_served'), findsOneWidget);
    expect(find.text('−10,00\u00a0€'), findsOneWidget);
    await tap(tester, 'close_button');
    expect(key('close_button'), findsNothing);
  });

  testWidgets('an open bill follows changes, and closes when it is gone', (
    tester,
  ) async {
    await pumpBills(tester, repository);
    await tap(tester, 'open_1');
    expect(tester.widget<Text>(key('due')).data, '€21.80');
    repository
      ..bills = [
        sampleBill('1', orders: [sampleOrder(1)]),
      ]
      ..sayChanged();
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(key('due')).data, '€15.90');
    expect(key('not_served'), findsNothing);
    repository
      ..bills = []
      ..sayChanged();
    await tester.pumpAndSettle();
    expect(key('due'), findsNothing);
    expect(find.text(BillsStrings.en.gone), findsOneWidget);
  });

  testWidgets('works everywhere', (tester) async {
    await checkEverywhere(tester, repository, () async {});
    await checkEverywhere(tester, repository, () => losePayment(tester));
    await checkEverywhere(tester, repository, () => tap(tester, 'open_1'));
  });

  test('counts orders in Slovenian', () {
    expect([1, 2, 4, 5, 11, 102].map(BillsStrings.sl.orders), [
      '1 naročilo',
      '2 naročili',
      '4 naročila',
      '5 naročil',
      '11 naročil',
      '102 naročili',
    ]);
  });

  // The last ones, because the real letters stay, and are too thin for the
  // contrast check.
  for (final (size, scale) in phones) {
    testWidgets('leaves every control in reach at $size with text x$scale', (
      tester,
    ) async {
      await tester.runAsync(loadRealmFonts);
      final bill = repository.bills.last;
      await pumpBills(tester, repository, size: size, textScale: scale);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
      await losePayment(tester);
      repository
        ..bills = [paidOnline(bill)]
        ..moneyBack = [sampleMoneyBack('m1')]
        ..sayChanged();
      await tester.pumpAndSettle();
      expect(key('lost'), findsOneWidget);
      expect(key('given_back_button'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);

      await tap(tester, 'dismiss_button');
      await tap(tester, 'open_2');
      expect(key('paying_online'), findsOneWidget);
      expect(key('cash_button'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(await controlsOutOfReach(tester.pumpAndSettle), isEmpty);
    });
  }
}
