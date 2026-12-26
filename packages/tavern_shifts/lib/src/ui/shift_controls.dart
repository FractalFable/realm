import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_ui/realm_ui.dart';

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
  (key) => RealmMenuButton<VoidCallback>(
    key: key,
    tooltip: '${strings.actions}: $label',
    color: color,
    onSelected: (run) => run(),
    options: [
      for (final (id, icon, text, run) in [
        ('edit', RealmIcons.edit, strings.edit, onEdit),
        ('delete', RealmIcons.delete, strings.delete, onDelete),
      ])
        RealmOption(
          key: ValueKey('tavern_shifts_$id'),
          value: run,
          identifier: 'tavern_shifts_$id',
          icon: Icon(icon),
          child: Text(text),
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
  final toasts = RealmToasts.of(context);
  final result = await context.read<ShiftsCubit>().change(change);
  if (result.errorOrNull case final error?
      when error.code != .unauthorized && error.code != .forbidden) {
    sayShiftText(toasts, strings.explain(error));
  }
  return result;
}

/// Shows [text] at the bottom, instead of what was there.
void sayShiftText(RealmToasts toasts, String text) => toasts.show(text);
