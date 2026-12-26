import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_floor/tavern_floor.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_reservations_admin/tavern_reservations_admin.dart';

/// The floor section, for everyone who is signed in. It shows what the bills
/// and the order board know, and who comes soon, and takes orders. So it needs a
/// [BillsCubit], an [OrderBoardCubit], a [StaffReservationsCubit] and an
/// [OrderEntryCubit] above it.
class FloorSection extends StatelessWidget {
  /// Creates the section.
  const FloorSection({super.key});

  @override
  Widget build(BuildContext context) {
    final bills = context.watch<BillsCubit>();
    final board = context.watch<OrderBoardCubit>();
    final reservations = context.watch<StaffReservationsCubit>();
    final ready = switch (reservations.state) {
      final StaffReservationsReady ready => ready,
      _ => null,
    };
    return FloorScreen(
      open: bills.state.open,
      calls: board.state.calls,
      isLive: bills.state.isLive && board.state.isLive,
      hasFailed:
          bills.state.error != null ||
          board.state.error != null ||
          // Without the others there is nothing to be out of date yet.
          (bills.state.open != null &&
              board.state.calls != null &&
              (reservations.state is StaffReservationsFailure ||
                  (ready?.isOutdated ?? false))),
      expected: ready == null
          ? null
          : (now: ready.list.now, reservations: ready.expected),
      finishing: board.state.moving,
      onRetry: () {
        unawaited(bills.refresh());
        unawaited(board.refresh());
        unawaited(reservations.refresh());
      },
      onOpenBill: (bill) => unawaited(openBill(context, bill)),
      tableAction: (table) =>
          OrderEntryButton(tables: bills.state.open?.tables, table: table),
      onFinishCall: (call) async => await board.finish(call) == null,
    );
  }
}
