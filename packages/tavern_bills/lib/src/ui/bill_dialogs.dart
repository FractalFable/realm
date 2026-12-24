import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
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

Widget _cancelButton(BuildContext context, BillsStrings strings) => control(
  'cancel_button',
  (key) => TextButton(
    key: key,
    onPressed: () => Navigator.pop(context),
    child: Text(strings.cancel),
  ),
);
