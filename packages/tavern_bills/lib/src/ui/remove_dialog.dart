import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'bill_controls.dart';
import 'bills_strings.dart';
import 'payment_controls.dart';

/// Asks how many pieces of [line] to take off [order]. Returns `null` if none.
Future<int?> askWhatToRemove(
  BuildContext context,
  OrderDto order,
  OrderLineDto line,
) => showRealmDialog(
  context: context,
  builder: (_) => _RemoveDialog(order: order, line: line),
);

class _RemoveDialog extends StatefulWidget {
  const _RemoveDialog({required this.order, required this.line});

  final OrderDto order;
  final OrderLineDto line;

  @override
  State<_RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<_RemoveDialog> {
  int _count = 1;

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final _RemoveDialog(:order, :line) = widget;
    final name = line.name.resolve(strings.name);
    final isLast = order.lines.length == 1 && _count == line.quantity;
    return RealmDialog(
      title: Text(strings.removeQuestion(name)),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            if (line.quantity > 1)
              CountStepper(
                id: 'remove_count',
                label: strings.picked(name, _count, line.quantity),
                count: _count,
                min: 1,
                max: line.quantity,
                strings: strings,
                onChanged: (count) => setState(() => _count = count),
              ),
            Text(
              [
                strings.removeAdvice,
                if (order.status case .placed || .accepted)
                  strings.removeInMaking,
                if (isLast) strings.removeLast,
              ].join('\n\n'),
            ),
          ],
        ),
      ),
      actions: [
        control(
          'cancel_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.cancel),
          ),
        ),
        control(
          'confirm_button',
          (key) => RealmButton(
            key: key,
            onPressed: () => Navigator.pop(context, _count),
            child: Text(
              strings.removeFor(
                Money(
                  minorUnits: line.unitPrice.minorUnits * _count,
                  currencyCode: line.unitPrice.currencyCode,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
