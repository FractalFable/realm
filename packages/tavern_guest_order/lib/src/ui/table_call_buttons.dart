import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';

import '../cubit/table_calls_cubit.dart';
import '../cubit/table_cubit.dart';
import 'order_strings.dart';

/// Calls the waiter or asks for the bill. Takes no space until the table is
/// known. Needs a [TableCubit] and a [TableCallsCubit] above it.
class TableCallButtons extends StatelessWidget {
  /// Creates the buttons in the language [languageCode].
  const TableCallButtons({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    if (context.watch<TableCubit>().state is! TableFound) {
      return const SizedBox.shrink();
    }
    final strings = OrderStrings.fromCode(languageCode);
    return BlocBuilder<TableCallsCubit, TableCalls>(
      builder: (context, calls) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Column(
          spacing: 4,
          children: [
            Wrap(
              alignment: .center,
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final kind in TableCallKind.values)
                  _button(context, kind, calls, strings),
              ],
            ),
            if (calls.failed case (kind: _, :final error))
              Semantics(
                liveRegion: true,
                child: Text(
                  strings.explainCall(error),
                  key: const ValueKey('tavern_order_call_message'),
                  textAlign: .center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(
    BuildContext context,
    TableCallKind kind,
    TableCalls calls,
    OrderStrings strings,
  ) {
    final colors = Theme.of(context).colorScheme;
    final isOpen = calls.open.contains(kind);
    final (id, icon) = switch (kind) {
      .waiter => (
        'tavern_order_call_waiter_button',
        Icons.room_service_outlined,
      ),
      .bill => ('tavern_order_ask_bill_button', Icons.payments_outlined),
    };
    return Semantics(
      identifier: id,
      liveRegion: isOpen,
      child: OutlinedButton.icon(
        key: ValueKey(id),
        // It cannot be pressed then, but what it says matters.
        style: isOpen
            ? OutlinedButton.styleFrom(
                disabledForegroundColor: colors.onSecondaryContainer,
                disabledBackgroundColor: colors.secondaryContainer,
              )
            : null,
        onPressed: isOpen || calls.sending.contains(kind)
            ? null
            : () => unawaited(context.read<TableCallsCubit>().call(kind)),
        icon: Icon(isOpen ? Icons.check : icon),
        label: Text(strings.call(kind, isOpen: isOpen)),
      ),
    );
  }
}
