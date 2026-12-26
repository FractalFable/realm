import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/order_entry_cubit.dart';
import 'entry_control.dart';
import 'order_entry_page.dart';
import 'order_entry_strings.dart';

/// Opens the page where staff take an order, and says when it has arrived.
/// While nobody knows whether the last one did, it leads there instead. Needs
/// an [OrderEntryCubit] above it.
class const OrderEntryButton({
  /// Every table of the venue, or `null` if they never arrived.
  required final List<BillTableDto>? tables,

  /// Where the guests sit, or `null` to ask.
  final BillTableDto? table,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final strings = OrderEntryStrings.of(context);
    final isUnsure = context.select<OrderEntryCubit, bool>(
      (cubit) => cubit.state.progress is EntryUnsure,
    );
    return entryControl(
      'open_button',
      (key) => FilledButton.icon(
        key: key,
        icon: Icon(isUnsure ? Icons.help_outline : Icons.add),
        label: Text(isUnsure ? strings.check : strings.enter),
        onPressed: switch (tables) {
          null => null,
          final tables => () => unawaited(_open(context, strings, tables)),
        },
      ),
    );
  }

  Future<void> _open(
    BuildContext context,
    OrderEntryStrings strings,
    List<BillTableDto> tables,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<OrderEntryCubit>()..open(table);
    // The page is above everything that this button can look things up in.
    final order = await Navigator.of(context).push(
      MaterialPageRoute<OrderDto>(
        builder: (_) => BlocProvider.value(
          value: cubit,
          child: OrderEntryPage(tables: tables),
        ),
      ),
    );
    if (order != null && messenger.mounted) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(strings.taken(order))));
    }
  }
}
