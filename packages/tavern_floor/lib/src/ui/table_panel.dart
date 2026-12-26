import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../floor_table.dart';
import 'floor_strings.dart';

/// Gives a control the same name for tests and for the browser.
Widget control(String id, Widget Function(Key key) build) => Semantics(
  identifier: 'tavern_floor_$id',
  child: build(ValueKey('tavern_floor_$id')),
);

/// What is going on at the chosen table, and what to do about it.
class TablePanel extends StatelessWidget {
  /// Creates the panel of [table].
  const TablePanel({
    required this.table,
    required this.now,
    required this.finishing,
    required this.onOpenBill,
    required this.onDone,
    required this.onClose,
    this.action,
    super.key,
  });

  /// What to show.
  final FloorTable table;

  /// What the venue's own clock shows, or `null` without reservations.
  final DateTime? now;

  /// The IDs of the calls that are being finished right now.
  final Set<String> finishing;

  /// Called with the bill to show.
  final ValueChanged<BillDto> onOpenBill;

  /// Called with the call that somebody has looked after.
  final ValueChanged<TableCallDto> onDone;

  /// Called when nobody wants to see this any more.
  final VoidCallback onClose;

  /// What else staff can do for this table, if anything.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final strings = FloorStrings.of(context);
    final bill = table.bill;
    return RealmCard(
      key: const ValueKey('tavern_floor_panel'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 12),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      strings.table(table.table.table),
                      style: context.texts.name,
                    ),
                  ),
                ),
                control(
                  'close_button',
                  (key) => RealmIconButton(
                    key: key,
                    tooltip: strings.close,
                    icon: const Icon(RealmIcons.close),
                    onPressed: onClose,
                  ),
                ),
              ],
            ),
            for (final call in table.calls)
              KeyedSubtree(
                key: ValueKey('call ${call.id}'),
                child: _row(
                  Text(strings.callSince(call)),
                  control(
                    'done_${call.kind.name}',
                    (key) => RealmButton(
                      key: key,
                      onPressed: finishing.contains(call.id)
                          ? null
                          : () => onDone(call),
                      child: Text(
                        strings.done,
                        semanticsLabel:
                            '${strings.done}: ${strings.call(call.kind)}',
                      ),
                    ),
                  ),
                ),
              ),
            if (now case final now?)
              for (final reservation in table.reservations)
                Text(strings.reservation(reservation, now: now)),
            if (bill == null)
              Text(strings.free)
            else
              _row(
                Text(strings.due(bill)),
                control(
                  'open_bill_button',
                  (key) => RealmButton.outline(
                    key: key,
                    onPressed: () => onOpenBill(bill),
                    child: Text(strings.openBill),
                  ),
                ),
              ),
            if (action case final action?)
              Align(alignment: .centerRight, child: action),
          ],
        ),
      ),
    );
  }

  /// Puts the button below the text if they do not fit next to each other.
  static Widget _row(Widget text, Widget button) => Wrap(
    alignment: .spaceBetween,
    crossAxisAlignment: .center,
    spacing: 8,
    children: [text, button],
  );
}
