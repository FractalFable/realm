import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'orders.dart';

/// Where a line is: in which order, and its [OrderLineDto.position].
typedef BillLine = ({String orderId, int position});

/// How many lines one [DiscountBillRequest] can name.
const maxDiscountedLines = 1000;

/// Makes lines of an open bill cost less, or as much as when they were ordered.
///
/// The discount is off what a line cost when it was ordered, so another one
/// replaces it and is not added to it. Sending the same one again changes
/// nothing more. What guests order later costs the same as always.
@immutable
class DiscountBillRequest({
  required final String billId,
  required List<BillLine> lines,

  /// How much less they cost, or 0 for no discount.
  required final int percentOff,

  /// What the bill came to on the screen, so that nobody changes one that they
  /// have not seen.
  required final Money seenTotal,
}) {
  this {
    if (percentOff != 0 && !isPercentOff(percentOff)) {
      throw ArgumentError.value(percentOff, 'percentOff', 'Expected 0 to 100.');
    }
    if (lines.isEmpty || lines.length > maxDiscountedLines) {
      throw ArgumentError.value(lines.length, 'lines', 'Out of range.');
    }
    if (lines.toSet().length != lines.length) {
      throw ArgumentError('Name each line once.', 'lines');
    }
  }

  /// Decodes a [DiscountBillRequest] from JSON.
  factory DiscountBillRequest.fromJson(Map<String, Object?> json) =>
      DiscountBillRequest(
        billId: field(json, 'billId'),
        lines: listField<Map<String, Object?>, BillLine>(json, 'lines', (line) {
          final position = field<int>(line, 'position');
          if (position < 0 || position >= maxOrderLines) {
            throw ArgumentError.value(position, 'position', 'Out of range.');
          }
          return (orderId: field(line, 'orderId'), position: position);
        }),
        percentOff: field(json, 'percentOff'),
        seenTotal: Money.fromJson(field(json, 'seenTotal')),
      );

  /// What to change.
  final List<BillLine> lines = List.unmodifiable(lines);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'billId': billId,
    'lines': [
      for (final (:orderId, :position) in lines)
        {'orderId': orderId, 'position': position},
    ],
    'percentOff': percentOff,
    'seenTotal': seenTotal.toJson(),
  };
}
