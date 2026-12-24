import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bills_cubit.dart';
import 'bill_controls.dart';
import 'bills_strings.dart';

/// Asks for a table other than [from]. It says at which ones there is an open
/// bill, as that changes.
Future<BillTableDto?> pickTable(
  BuildContext context, {
  required String title,
  required BillsCubit bills,
  required BillTableDto from,
}) {
  final strings = BillsStrings.of(context);
  return showDialog(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: BlocBuilder<BillsCubit, BillsState>(
          bloc: bills,
          builder: (context, state) {
            final tables = [
              for (final table in state.open?.tables ?? const <BillTableDto>[])
                if (table.id != from.id) table,
            ];
            final taken = {
              for (final bill in state.open?.bills ?? const <BillDto>[])
                bill.table.id,
            };
            return Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                if (tables.isEmpty) Text(strings.noOtherTable),
                for (final table in tables)
                  KeyedSubtree(
                    // Two zones can have a table with the same name.
                    key: ValueKey('table ${table.id}'),
                    child: control(
                      'move_to_${table.table.name}',
                      (key) => ListTile(
                        key: key,
                        contentPadding: .zero,
                        title: Text(strings.table(table)),
                        subtitle: taken.contains(table.id)
                            ? Text(strings.joins)
                            : null,
                        onTap: () => Navigator.pop(context, table),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      actions: [_cancelButton(context, strings)],
    ),
  );
}

/// Asks whether to record a payment.
Future<bool> confirmPayment(
  BuildContext context, {
  required PaymentMethod method,
  required Money amount,
}) async {
  final strings = BillsStrings.of(context);
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(strings.takeQuestion(method, amount)),
      content: Text(strings.cannotUndo),
      actions: [
        _cancelButton(context, strings),
        control(
          'confirm_button',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.take(amount)),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

/// Asks whether [payment] never happened. The bill opens again if it [isPaid].
Future<bool> confirmUndo(
  BuildContext context,
  PaymentDto payment, {
  required bool isPaid,
}) async {
  final strings = BillsStrings.of(context);
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(strings.undoQuestion(payment)),
      content: SizedBox(
        width: 400,
        child: Text(
          [
            strings.undoOnly,
            if (isPaid) strings.undoReopens else strings.undoOpen,
          ].join('\n\n'),
        ),
      ),
      actions: [
        _cancelButton(context, strings),
        control(
          'confirm_button',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.undo),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

/// Asks whether a guest has got [money] back, because nobody can undo that.
Future<bool> confirmGivenBack(BuildContext context, MoneyBackDto money) async {
  final strings = BillsStrings.of(context);
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(strings.givenBackQuestion(money)),
      content: Text(strings.givenBackDetails(money)),
      actions: [
        _cancelButton(context, strings),
        control(
          'confirm_button',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.givenBack),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

Widget _cancelButton(BuildContext context, BillsStrings strings) => control(
  'cancel_button',
  (key) => TextButton(
    key: key,
    onPressed: () => Navigator.pop(context),
    child: Text(strings.cancel),
  ),
);
