import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_guest_order/tavern_guest_order.dart';

import '../sample.dart';

void main() {
  late FakeGuestOrderRepository repository;
  late OrderTokenStore tokens;
  late List<Uri> pages;
  BillCubit open() => BillCubit(repository, tokens, open: pages.add);
  Future<void> pay(BillCubit cubit, [String email = ' Guest@Example.com ']) =>
      cubit.pay(email: email, languageCode: 'sl');

  setUp(() {
    repository = FakeGuestOrderRepository()..bill = bill(380);
    tokens = .inMemory()..add(.random());
    pages = [];
  });

  testWidgets('opens the payment page for what the guest saw', (tester) async {
    final cubit = open();
    await cubit.refresh();
    await pay(cubit);
    expect(pages.single, Uri.https('example.com', '/pay'));
    final request = repository.payments.single;
    expect(request.amount, lager.price);
    expect(request.email, 'guest@example.com');
    expect(request.languageCode, 'sl');
    // Nobody can start another one while the browser leaves.
    expect(cubit.state, BillState(bill: bill(380), isStarting: true));
    await cubit.refresh();
    await pay(cubit);
    expect(repository.payments, hasLength(1));
    await tester.pump(cubit.interval);
    expect(cubit.state.canPay, isTrue);
    await cubit.close();
  });

  test('starts one payment, and none without an address or a debt', () async {
    final cubit = open();
    await pay(cubit); // Nobody knows the bill yet.
    await cubit.refresh();
    for (final email in ['nobody', 'guest@example', 'a@b.', 'a@.com']) {
      await pay(cubit, email);
    }
    expect(repository.payments, isEmpty);
    await Future.wait([pay(cubit), pay(cubit)]);
    expect(repository.payments, hasLength(1));
    repository.bill = bill(0, .paid);
    await cubit.refresh();
    await pay(cubit);
    expect(repository.payments, hasLength(1));
    await cubit.close();
  });

  test('shows the new amount with the reason', () async {
    final cubit = open();
    await cubit.refresh();
    repository
      ..bill = bill(760)
      ..billErrors.add(menuChanged);
    await pay(cubit);
    expect(pages, isEmpty);
    expect(cubit.state, BillState(bill: bill(760), error: menuChanged));
    repository.bill = bill(450);
    await cubit.refresh();
    expect(cubit.state.error, isNull);
    await cubit.close();
  });

  testWidgets('keeps the reason until the new amount arrives', (tester) async {
    final cubit = open();
    await cubit.refresh();
    repository
      ..bill = bill(760)
      ..billErrors.addAll([menuChanged, offline]);
    await pay(cubit);
    expect(cubit.state, BillState(bill: bill(380), error: menuChanged));
    await tester.pump(cubit.interval);
    expect(cubit.state, BillState(bill: bill(760), error: menuChanged));
    await cubit.close();
  });

  test('has nothing to wait for once the staff took the money', () async {
    repository.bill = bill(0, .pending);
    final cubit = open();
    await cubit.refresh();
    expect(cubit.state.isWaiting, isFalse);
    await cubit.close();
  });

  testWidgets('keeps asking while somebody pays', (tester) async {
    repository.bill = bill(380, .pending);
    final cubit = open();
    await cubit.refresh();
    repository.billErrors.add(offline); // It keeps trying.
    await tester.pump(cubit.interval);
    expect(cubit.state.isWaiting, isTrue);
    repository.bill = bill(0, .paid);
    await tester.pump(cubit.interval);
    expect(cubit.state.bill, bill(0, .paid));
    // Fails if there is still a timer now.
  });

  test('asks nothing without orders, or after it is closed', () async {
    repository.billErrors.add(offline);
    tokens = .inMemory();
    final cubit = open();
    await cubit.refresh();
    expect(repository.billErrors, hasLength(1));
    await cubit.close();
    tokens.add(.random());
    await cubit.refresh();
    expect(repository.billErrors, hasLength(1));
  });
}
