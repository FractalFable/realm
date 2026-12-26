import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/shifts_cubit.dart';
import 'shift_controls.dart';
import 'shift_dialogs.dart';
import 'shifts_strings.dart';

/// Lists the kinds of shift, to add, change and delete them.
///
/// Needs a [ShiftsCubit] above [context].
Future<void> showShiftTypes(BuildContext context) {
  final cubit = context.read<ShiftsCubit>();
  return showRealmDialog(
    context: context,
    builder: (_) =>
        BlocProvider.value(value: cubit, child: const _TypesDialog()),
  );
}

class _TypesDialog extends StatefulWidget {
  const _TypesDialog();

  @override
  State<_TypesDialog> createState() => _TypesDialogState();
}

class _TypesDialogState extends State<_TypesDialog> {
  @override
  Widget build(BuildContext context) {
    final strings = ShiftsStrings.of(context);
    final state = context.watch<ShiftsCubit>().state;
    return RealmDialog(
      key: const ValueKey('tavern_shifts_types_dialog'),
      title: Text(strings.types),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Text(strings.typesHint),
            const SizedBox(height: 8),
            if (state case ShiftsReady(:final schedule))
              if (schedule.types.isEmpty)
                Text(strings.noTypes)
              else
                for (final type in schedule.types) _row(context, strings, type),
          ],
        ),
      ),
      actions: [
        shiftControl(
          'close_types_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
        ),
        shiftControl(
          'add_type_button',
          (key) => RealmButton(
            key: key,
            onPressed: () => _edit(null),
            child: Text(strings.addType),
          ),
        ),
      ],
    );
  }

  Widget _row(BuildContext context, ShiftsStrings strings, ShiftTypeDto type) =>
      Row(
        key: ValueKey('type ${type.id}'),
        children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: .start,
                children: [
                  Text(type.name, style: context.texts.body),
                  Text(strings.hours(type.hours)),
                ],
              ),
            ),
          ),
          changeMenu(
            id: 'type_menu_${type.id}',
            strings: strings,
            label: type.name,
            onEdit: () => _edit(type),
            onDelete: () => _delete(strings, type),
          ),
        ],
      );

  Future<void> _edit(ShiftTypeDto? type) async =>
      _closeIfOver(await editShiftType(context, type));

  /// Closes this if there is nothing to show or to change any more. The screen
  /// below says why.
  void _closeIfOver(ApiResult<void>? answer) {
    final isRefused = switch (answer?.errorOrNull?.code) {
      .unauthorized || .forbidden => true,
      _ => false,
    };
    if (mounted &&
        (isRefused || context.read<ShiftsCubit>().state is ShiftsFailure) &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.pop(context);
    }
  }

  Future<void> _delete(ShiftsStrings strings, ShiftTypeDto type) async {
    if (await confirmDelete(
          context,
          text: '${type.name}, ${strings.hours(type.hours)}',
        ) &&
        mounted) {
      _closeIfOver(
        await tellIfFailed(context, (shifts) => shifts.deleteType(type.id)),
      );
    }
  }
}
