import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// How a waiter says how much the next guest pays.
enum PartMode {
  /// Everything that is due.
  all,

  /// An amount that the waiter types.
  amount,

  /// An equal share.
  split,

  /// What the guest had.
  lines,
}

/// Names a line by the id of its order and its [OrderLineDto.position], because
/// other lines can go away meanwhile.
typedef LineKey = (String orderId, int position);

/// Names the line of [order] at [index]. An older server sends no position, and
/// never takes a line away either.
LineKey lineKey(OrderDto order, int index) =>
    (order.id, order.lines[index].position ?? index);

/// What part of a bill the next guest pays.
@immutable
class const PartChoice({
  final PartMode mode = .all,

  /// What the waiter has typed, for [PartMode.amount].
  final String text = '',

  /// How many people still have to pay, for [PartMode.split].
  final int people = 2,

  /// How many of each line the guest pays, for [PartMode.lines].
  final Map<LineKey, int> picked = const {},
}) {
  /// The most people that can share a bill.
  static const maxPeople = 50;

  /// Copies this choice with some values replaced.
  PartChoice copyWith({
    PartMode? mode,
    String? text,
    int? people,
    Map<LineKey, int>? picked,
  }) => PartChoice(
    mode: mode ?? this.mode,
    text: text ?? this.text,
    people: people ?? this.people,
    picked: picked ?? this.picked,
  );

  /// The choice for the next guest, once this part is paid.
  PartChoice next() => PartChoice(
    mode: mode == .split && people <= 2 ? .all : mode,
    people: people <= 2 ? 2 : people - 1,
  );

  /// What to take for [bill] as it is now: never more than is due. It is `null`
  /// while there is nothing to take, or the typed amount makes no sense.
  Money? of(BillDto bill) {
    final due = bill.due;
    if (due.minorUnits < 1) {
      return null;
    }
    return switch (mode) {
      .all => due,
      .amount => switch (Money.tryParse(text, currencyCode: due.currencyCode)) {
        final money?
            when money.minorUnits > 0 && money.minorUnits <= due.minorUnits =>
          money,
        _ => null,
      },
      .split => equalShare(due, people: people),
      .lines => _priceOfPicked(bill),
    };
  }

  /// How many of a line are picked. An order can have changed since.
  int pickedOf(OrderDto order, int index) =>
      (picked[lineKey(order, index)] ?? 0).clamp(
        0,
        order.lines[index].quantity,
      );

  Money? _priceOfPicked(BillDto bill) {
    var sum = 0;
    for (final order in bill.orders) {
      for (final (index, line) in order.lines.indexed) {
        sum += line.unitPrice.minorUnits * pickedOf(order, index);
      }
    }
    // Some of these can be paid already, with an earlier part.
    return switch (sum) {
      < 1 => null,
      _ when sum > bill.due.minorUnits => bill.due,
      _ => Money(minorUnits: sum, currencyCode: bill.due.currencyCode),
    };
  }
}
