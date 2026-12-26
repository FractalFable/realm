import 'package:flutter_test/flutter_test.dart';
import 'package:tavern_bills/src/ui/part_choice.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../sample.dart';

void main() {
  final bill = sampleBill('1', orders: [sampleOrder(1)]);

  /// The same bill with only 5.00 left to pay.
  final partPaid = sampleBill(
    '1',
    orders: [sampleOrder(1)],
    payments: [PaymentDto(method: .cash, amount: euros(1090))],
  );
  final paid = sampleBill('1', orders: []);

  test('takes everything, also after the bill has changed', () {
    expect(const PartChoice().of(bill), euros(1590));
    expect(const PartChoice().of(partPaid), euros(500));
    for (final mode in PartMode.values) {
      expect(PartChoice(mode: mode).of(paid), isNull);
    }
  });

  test('takes a typed amount up to what is due', () {
    for (final (text, cents) in [
      ('5', 500),
      ('15,90', 1590),
      ('15.91', null),
      ('0', null),
      ('0.00', null),
      ('-1', null),
      ('1.234', null),
      ('', null),
    ]) {
      expect(
        PartChoice(mode: .amount, text: text).of(bill)?.minorUnits,
        cents,
        reason: text,
      );
    }
    expect(const PartChoice(mode: .amount, text: '6').of(partPaid), isNull);
  });

  test('splits until the last one pays the rest', () {
    var choice = const PartChoice(mode: .split, people: 3);
    expect(choice.of(bill), euros(530));
    choice = choice.next();
    expect((choice.mode, choice.people), (PartMode.split, 2));
    expect(choice.next().mode, PartMode.all);
  });

  test('adds up what is picked, but never more than is due', () {
    PartChoice pick(int lagers, int soups) => PartChoice(
      mode: .lines,
      picked: {('o1', 0): lagers, ('o1', 1): soups, ('gone', 0): 1},
    );
    expect(pick(0, 0).of(bill), isNull);
    expect(pick(2, 1).of(bill), euros(1210));
    expect(pick(9, 0).of(bill), euros(1140)); // There are only three.
    expect(pick(2, 1).of(partPaid), euros(500));
    expect(pick(2, 1).next().picked, isEmpty);
  });

  test('keeps what is picked when another line goes away', () {
    final OrderDto(:id, :number, :table, :status, :placedAt, :lines) =
        sampleOrder(1);
    final less = sampleBill(
      '1',
      orders: [
        OrderDto(
          id: id,
          number: number,
          table: table,
          status: status,
          placedAt: placedAt,
          lines: [lines.last],
          note: null,
          total: euros(450),
        ),
      ],
    );
    const soup = PartChoice(mode: .lines, picked: {('o1', 1): 1});
    expect(soup.of(bill), euros(450));
    expect(soup.of(less), euros(450));
    expect(
      const PartChoice(mode: .lines, picked: {('o1', 0): 1}).of(less),
      isNull,
    );
  });

  test('tells lines apart that an older server sent without a position', () {
    final OrderDto(:id, :number, :table, :status, :placedAt, :lines, :total) =
        sampleOrder(1);
    final order = OrderDto(
      id: id,
      number: number,
      table: table,
      status: status,
      placedAt: placedAt,
      lines: [
        for (final line in lines)
          OrderLineDto(
            name: line.name,
            quantity: line.quantity,
            unitPrice: line.unitPrice,
          ),
      ],
      note: null,
      total: total,
    );
    final soup = PartChoice(mode: .lines, picked: {lineKey(order, 1): 1});
    expect(soup.of(sampleBill('1', orders: [order])), euros(450));
  });
}
