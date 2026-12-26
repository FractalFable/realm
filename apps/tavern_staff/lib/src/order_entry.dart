import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_auth_ui/tavern_auth_ui.dart';
import 'package:tavern_bills/tavern_bills.dart';
import 'package:tavern_order_board/tavern_order_board.dart';
import 'package:tavern_order_entry/tavern_order_entry.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Keeps the order that somebody is taking in every section of the app, so that
/// one without an answer is not forgotten when the waiter looks at something
/// else. It needs an [OrderEntryRepository], an [OrderBoardCubit] and a
/// [BillsCubit], which knows the tables, above it.
class const OrderEntryKeeper({
  /// What can show an [OrderEntryButton].
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (context) {
      // Answers can come after the person has signed out.
      final sessions = context.read<SessionCubit>();
      final entry = OrderEntryCubit(
        _QuietOrders(context.read(), context.read()),
        onRefused: () => unawaited(sessions.refresh()),
      );
      if (context.read<BillsCubit>().state.open case final open?) {
        entry.updateTables(open.tables);
      }
      return entry;
    },
    // Tables can come and go while somebody is taking an order.
    child: BlocListener<BillsCubit, BillsState>(
      listenWhen: (before, after) => before.open != after.open,
      listener: (context, state) {
        if (state.open case final open?) {
          context.read<OrderEntryCubit>().updateTables(open.tables);
        }
      },
      child: child,
    ),
  );
}

/// Takes orders without ringing on the device that they come from.
final class const _QuietOrders(
  final OrderEntryRepository _orders,
  final OrderBoardCubit _board,
) implements OrderEntryRepository {
  @override
  Future<ApiResult<MenuDto>> fetchMenu() => _orders.fetchMenu();

  @override
  Future<ApiResult<OrderDto>> take(TakeOrderRequest request) =>
      _board.quietly(() => _orders.take(request));
}
