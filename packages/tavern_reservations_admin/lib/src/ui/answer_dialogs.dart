import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/staff_reservations_cubit.dart';
import 'staff_reservations_strings.dart';

/// Gives a control the same name for tests and for the browser.
Widget control(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_reservations_admin_$id',
  child: build(ValueKey('tavern_reservations_admin_$id')),
);

/// Asks which table the guests of [reservation] get, and shows what else is
/// planned there: first what is [known], and then what the [cubit] hears.
/// Returns `null` if staff change their mind, and otherwise the table, which can
/// be none.
Future<({String? tableId})?> chooseTable(
  BuildContext context,
  ReservationDto reservation,
  StaffReservationsReady known,
  StaffReservationsCubit cubit,
) => showDialog(
  context: context,
  builder: (_) => BlocBuilder<StaffReservationsCubit, StaffReservationsState>(
    bloc: cubit,
    builder: (_, state) => _TableDialog(
      reservation,
      state is StaffReservationsReady ? state : known,
    ),
  ),
);

/// Asks whether to decline [reservation]. The venue's clock shows [now].
Future<bool> confirmDecline(
  BuildContext context,
  ReservationDto reservation, {
  required DateTime now,
}) async {
  final strings = StaffReservationsStrings.of(context);
  final isSure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(strings.declineTitle),
      content: Text(
        '${_describe(reservation, strings, now)}\n${strings.declineHint}',
      ),
      actions: [
        control(
          'back_button',
          (key) => TextButton(
            key: key,
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.back),
          ),
        ),
        control(
          'decline_yes',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.decline),
          ),
        ),
      ],
    ),
  );
  return isSure ?? false;
}

String _describe(
  ReservationDto reservation,
  StaffReservationsStrings strings,
  DateTime now,
) => [
  reservation.name,
  strings.day(reservation.at, now: now),
  strings.time(reservation.at),
  strings.people(reservation.guests),
].join(' · ');

class _TableDialog extends StatefulWidget {
  const _TableDialog(this.reservation, this.known);

  final ReservationDto reservation;
  final StaffReservationsReady known;

  @override
  State<_TableDialog> createState() => _TableDialogState();
}

class _TableDialogState extends State<_TableDialog> {
  late String? _chosen = widget.reservation.tableId;

  /// Not a table that is gone by now.
  String? get _tableId => widget.known.list.tables
      .where((table) => table.id == _chosen)
      .firstOrNull
      ?.id;

  @override
  Widget build(BuildContext context) {
    final strings = StaffReservationsStrings.of(context);
    final _TableDialog(:reservation, :known) = widget;
    return AlertDialog(
      scrollable: true,
      title: Text(strings.whichTable),
      content: RadioGroup<String?>(
        groupValue: _tableId,
        onChanged: (id) => setState(() => _chosen = id),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Text(_describe(reservation, strings, known.list.now)),
            if (reservation.note case final note?) Text(note),
            const SizedBox(height: 8),
            _choice(null, strings.noTable),
            for (final ReservationTableDto(:id, :table) in known.list.tables)
              _choice(
                id,
                strings.table(table),
                hint: switch (known.othersAt(id, reservation)) {
                  [] => null,
                  final others => strings.alsoAt(others),
                },
              ),
          ],
        ),
      ),
      actions: [
        control(
          'back_button',
          (key) => TextButton(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.back),
          ),
        ),
        control(
          'save_button',
          (key) => FilledButton(
            key: key,
            onPressed: () => Navigator.pop(context, (tableId: _tableId)),
            child: Text(
              reservation.status == .accepted ? strings.save : strings.accept,
            ),
          ),
        ),
      ],
    );
  }

  Widget _choice(String? id, String label, {String? hint}) => control(
    'table_${id ?? 'none'}',
    (key) => RadioListTile<String?>(
      key: key,
      value: id,
      contentPadding: .zero,
      title: Text(label),
      subtitle: hint == null
          ? null
          : Text(
              hint,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
    ),
  );
}
