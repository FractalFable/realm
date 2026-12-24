import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_floor/tavern_floor.dart';
import 'package:tavern_order_board/tavern_order_board.dart';

/// The floor section, for everyone who is signed in. It shows what the bills
/// and the order board know, so it needs a [BillsCubit] and an
/// [OrderBoardCubit] above it.
class FloorSection extends StatelessWidget {
  /// Creates the section.
  const FloorSection({super.key});

  @override
  Widget build(BuildContext context) {
    final bills = context.watch<BillsCubit>();
    final board = context.watch<OrderBoardCubit>();
    return FloorScreen(
      open: bills.state.open,
      calls: board.state.calls,
      isLive: bills.state.isLive && board.state.isLive,
      hasFailed: bills.state.error != null || board.state.error != null,
      finishing: board.state.moving,
      onRetry: () {
        unawaited(bills.refresh());
        unawaited(board.refresh());
      },
      onOpenBill: (bill) => unawaited(openBill(context, bill)),
      onFinishCall: (call) async => await board.finish(call) == null,
    );
  }
}
