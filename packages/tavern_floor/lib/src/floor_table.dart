import 'package:tavern_protocol/tavern_protocol.dart';

/// A table, and what is going on there now.
class const FloorTable({
  required final BillTableDto table,

  /// What its guests still have to pay, or `null` if they owe nothing.
  required final BillDto? bill,

  /// What its guests have called for, oldest first.
  required final List<TableCallDto> calls,
}) {
  /// Puts together what the server says about each table, in its order.
  static List<FloorTable> all(OpenBillsDto open, List<TableCallDto> calls) {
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
        ),
    ];
  }

  /// The ID of the table.
  String get id => table.id;

  /// What staff call the table, such as `12`.
  String get name => table.table.name;

  /// Where the table stands, or `null` if it has no zone.
  String? get zone => table.table.zone;
}
