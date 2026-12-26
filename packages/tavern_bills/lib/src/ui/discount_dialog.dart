import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'bill_controls.dart';
import 'bills_strings.dart';

/// Which lines of a bill get how much off. 0 takes a discount back.
typedef DiscountChoice = ({List<BillLine> lines, int percentOff});

/// The lines of [bill] that can cost less. An older server does not say which
/// is which.
Map<BillLine, OrderLineDto> discountableLines(BillDto bill) => {
  for (final order in bill.orders)
    for (final line in order.lines)
      if (line.position case final position?)
        (orderId: order.id, position: position): line,
};

/// Asks how much to take off [bill], and off what. Returns `null` for nothing
/// new.
Future<DiscountChoice?> askForDiscount(BuildContext context, BillDto bill) =>
    showRealmDialog(
      context: context,
      canDismiss: false, // A stray tap would lose what is ticked.
      builder: (_) => _DiscountDialog(bill),
    );

class _DiscountDialog extends StatefulWidget {
  const _DiscountDialog(this.bill);

  final BillDto bill;

  @override
  State<_DiscountDialog> createState() => _DiscountDialogState();
}

class _DiscountDialogState extends State<_DiscountDialog> {
  late final Map<BillLine, OrderLineDto> _lines = discountableLines(
    widget.bill,
  );
  late final Set<BillLine> _ticked = {..._lines.keys};
  final _percent = TextEditingController();

  @override
  void dispose() {
    _percent.dispose();
    super.dispose();
  }

  int? get _percentOff => switch (int.tryParse(_percent.text.trim())) {
    final percent? when isPercentOff(percent) => percent,
    _ => null,
  };

  /// What the bill comes to with [percentOff].
  Money _totalWith(int percentOff) => Money(
    minorUnits: _ticked.fold(widget.bill.total.minorUnits, (sum, key) {
      final line = _lines[key]!;
      final less = line.unitPrice - line.withPercentOff(percentOff).unitPrice;
      return sum - less.minorUnits * line.quantity;
    }),
    currencyCode: widget.bill.total.currencyCode,
  );

  void _answer(int percentOff) =>
      Navigator.pop(context, (lines: _ticked.toList(), percentOff: percentOff));

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final percentOff = _percentOff;
    final BillDto(:total, :due) = widget.bill;
    final wouldBe = percentOff == null ? null : _totalWith(percentOff);
    final isPaid =
        wouldBe != null &&
        wouldBe.minorUnits < total.minorUnits - due.minorUnits;
    return RealmDialog(
      title: Text(strings.discount),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Text(strings.discountAdvice),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final percent in const [10, 20, 50, 100])
                  control(
                    'percent_$percent',
                    (key) => RealmChip(
                      key: key,
                      selected: percent == percentOff,
                      onSelected: (_) =>
                          setState(() => _percent.text = '$percent'),
                      child: Text('$percent %'),
                    ),
                  ),
              ],
            ),
            control(
              'percent_field',
              (key) => RealmTextField(
                key: key,
                controller: _percent,
                keyboardType: .number,
                label: strings.percentOff,
                suffix: const Text('%'),
                error: _percent.text.isEmpty || percentOff != null
                    ? null
                    : strings.wrongPercent,
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_lines.length > 1)
              for (final (index, MapEntry(:key, value: line))
                  in _lines.entries.indexed)
                control(
                  'discount_line_$index',
                  (id) => RealmCheckTile(
                    key: id,
                    padding: EdgeInsets.zero,
                    title: Text(strings.lineOnBill(line)),
                    value: _ticked.contains(key),
                    onChanged: (isOn) => setState(
                      () => isOn ? _ticked.add(key) : _ticked.remove(key),
                    ),
                  ),
                ),
            if (isPaid)
              LiveText(strings.discountPaid, id: 'discount_paid')
            else if (wouldBe != null && _ticked.isNotEmpty)
              LiveText(
                wouldBe.minorUnits == 0
                    ? strings.discountAll
                    : strings.billWouldBe(wouldBe),
                id: 'would_be',
                isError: false,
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
        if (_lines.values.any((line) => line.percentOff != null))
          control(
            'no_discount_button',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: _ticked.isEmpty ? null : () => _answer(0),
              child: Text(strings.noDiscount),
            ),
          ),
        control(
          'confirm_button',
          (key) => RealmButton(
            key: key,
            onPressed: percentOff == null || isPaid || _ticked.isEmpty
                ? null
                : () => _answer(percentOff),
            child: Text(strings.discount),
          ),
        ),
      ],
    );
  }
}
