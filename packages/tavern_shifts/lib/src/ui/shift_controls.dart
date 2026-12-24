import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:realm_protocol/realm_protocol.dart';

import '../cubit/shifts_cubit.dart';
import '../repositories/shift_repository.dart';
import 'shifts_strings.dart';

/// Gives a control the same name for tests and for the browser.
Widget shiftControl(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_shifts_$id',
  child: build(ValueKey('tavern_shifts_$id')),
);

/// The button that opens "Edit" and "Delete" for what [label] names.
Widget changeMenu({
  required String id,
  required ShiftsStrings strings,
  required String label,
  required VoidCallback onEdit,
  required VoidCallback onDelete,
  Color? color,
}) => shiftControl(
  id,
  (key) => PopupMenuButton<VoidCallback>(
    key: key,
    tooltip: '${strings.actions}: $label',
    iconColor: color,
    onSelected: (run) => run(),
    itemBuilder: (_) => [
      for (final (id, icon, text, run) in [
        ('edit', Icons.edit_outlined, strings.edit, onEdit),
        ('delete', Icons.delete_outlined, strings.delete, onDelete),
      ])
        PopupMenuItem(
          key: ValueKey('tavern_shifts_$id'),
          value: run,
          child: Semantics(
            identifier: 'tavern_shifts_$id',
            child: Row(spacing: 12, children: [Icon(icon), Text(text)]),
          ),
        ),
    ],
  ),
);

/// Makes a change, and says so if it failed. The app itself deals with errors
/// about the session.
Future<ApiResult<void>> tellIfFailed(
  BuildContext context,
  Future<ApiResult<void>> Function(ShiftRepository shifts) change,
) async {
  final strings = ShiftsStrings.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await context.read<ShiftsCubit>().change(change);
  if (result.errorOrNull case final error?
      when error.code != .unauthorized && error.code != .forbidden) {
    sayShiftText(messenger, strings.explain(error));
  }
  return result;
}

/// Shows [text] at the bottom, instead of what was there.
void sayShiftText(ScaffoldMessengerState messenger, String text) => messenger
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(text)));
