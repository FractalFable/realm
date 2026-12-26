import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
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
                  style: TextStyle(color: context.colors.danger),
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
    final isOpen = calls.open.contains(kind);
    final (id, icon) = switch (kind) {
      .waiter => ('tavern_order_call_waiter_button', RealmIcons.callBell),
      .bill => ('tavern_order_ask_bill_button', RealmIcons.coins),
    };
    final text = strings.call(kind, isOpen: isOpen);
    if (isOpen) {
      return Semantics(
        identifier: id,
        liveRegion: true,
        child: RealmTag(
          key: ValueKey(id),
          tone: .good,
          icon: const Icon(RealmIcons.check),
          child: Text(
            text,
            style: TextStyle(fontSize: context.texts.label.fontSize),
          ),
        ),
      );
    }
    return Semantics(
      identifier: id,
      child: RealmButton.outline(
        key: ValueKey(id),
        onPressed: calls.sending.contains(kind)
            ? null
            : () => unawaited(context.read<TableCallsCubit>().call(kind)),
        icon: Icon(icon),
        child: Text(text),
      ),
    );
  }
}
