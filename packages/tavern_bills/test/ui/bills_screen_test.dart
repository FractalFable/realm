import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:realm_client/realm_client.dart';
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

  testWidgets('works everywhere', (tester) async {
    await checkEverywhere(tester, repository, () async {});
    await checkEverywhere(tester, repository, () => losePayment(tester));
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
}
