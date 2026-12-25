import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Who is expected to come, and what the venue's own clock shows.
typedef ExpectedGuests = ({DateTime now, List<ReservationDto> reservations});

/// A table, and what is going on there now.
class const FloorTable({
  required final BillTableDto table,

  /// What its guests still have to pay, or `null` if they owe nothing.
  required final BillDto? bill,

  /// What its guests have called for, oldest first.
  required final List<TableCallDto> calls,

  /// The guests that staff keep it free for, by time.
  required final List<ReservationDto> reservations,

  /// Whether one of them comes so soon that nobody else should sit there.
  required final bool isReserved,
}) {
  /// Puts together what the server says about each table, in its order.
  static List<FloorTable> all(
    OpenBillsDto open,
    List<TableCallDto> calls, [
    ExpectedGuests? expected,
  ]) {
    final bills = {for (final bill in open.bills) bill.table.id: bill};
    return [
      for (final table in open.tables)
        FloorTable(
          table: table,
          bill: bills[table.id],
          calls: [
            for (final call in calls)
              // No two tables of a zone have the same name.
              if (call.table == table.table) call,
          ],
          reservations: _at(table, expected),
          isReserved: _at(
            table,
            expected,
          ).any((one) => one.at.isBefore(expected!.now.add(reservationLength))),
        ),
    ];
  }

  static List<ReservationDto> _at(
    BillTableDto table,
    ExpectedGuests? expected,
  ) => [
    for (final one in expected?.reservations ?? const <ReservationDto>[])
      if (one.tableId == table.id) one,
  ];

  /// The ID of the table.
  String get id => table.id;

  /// What staff call the table, such as `12`.
  String get name => table.table.name;

  /// Where the table stands, or `null` if it has no zone.
  String? get zone => table.table.zone;
}
