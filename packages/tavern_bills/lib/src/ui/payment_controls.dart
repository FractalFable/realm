import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'bill_controls.dart';
import 'bills_strings.dart';
import 'part_choice.dart';

/// Lets the waiter choose what part of [bill] the next guest pays. The lines of
/// the orders have their own steppers for [PartMode.lines].
class PartPicker extends StatelessWidget {
  /// Creates the picker.
  const PartPicker({
    required this.bill,
    required this.choice,
    required this.amount,
    required this.strings,
    required this.onChanged,
    super.key,
  });

  /// The bill.
  final BillDto bill;

  /// What is chosen now.
  final PartChoice choice;

  /// Holds the text of [choice].
  final TextEditingController amount;

  /// The texts.
  final BillsStrings strings;

  /// Called with the new choice, or `null` while nobody may change it.
  final ValueChanged<PartChoice>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return Column(
      crossAxisAlignment: .stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final (mode, label) in [
              (PartMode.all, strings.partAll),
              (PartMode.amount, strings.partAmount),
              (PartMode.split, strings.partSplit),
              (PartMode.lines, strings.partLines),
            ])
              control(
                'part_${mode.name}',
                (key) => ChoiceChip(
                  key: key,
                  label: Text(label),
                  selected: choice.mode == mode,
                  onSelected: onChanged == null
                      ? null
                      : (_) => onChanged(choice.copyWith(mode: mode)),
                ),
              ),
          ],
        ),
        if (choice.mode == .amount)
          control(
            'amount_field',
            (key) => TextField(
              key: key,
              controller: amount,
              enabled: onChanged != null,
              autofocus: true,
              keyboardType: const .numberWithOptions(decimal: true),
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: strings.partAmount,
                suffixText: bill.due.currencyCode,
                errorText: choice.text.isEmpty || choice.of(bill) != null
                    ? null
                    : strings.wrongAmount(bill.due),
                errorMaxLines: 3,
              ),
              onChanged: (text) => onChanged?.call(choice.copyWith(text: text)),
            ),
          ),
        if (choice.mode == .split)
          CountStepper(
            id: 'people',
            label: strings.people(choice.people),
            count: choice.people,
            min: 2,
            max: PartChoice.maxPeople,
            strings: strings,
            onChanged: onChanged == null
                ? null
                : (people) => onChanged(choice.copyWith(people: people)),
          ),
      ],
    );
  }
}

/// A count with a button for one less and one for one more.
class CountStepper extends StatelessWidget {
  /// Creates the stepper. Its buttons are called [id] and `_less` or `_more`.
  const CountStepper({
    required this.id,
    required this.label,
    required this.count,
    required this.min,
    required this.max,
    required this.strings,
    required this.onChanged,
    super.key,
  });

  /// The start of the names of the buttons.
  final String id;

  /// Says what is counted, and how many.
  final String label;

  /// The count, from [min] to [max].
  final int count;

  /// The lowest count.
  final int min;

  /// The highest count.
  final int max;

  /// The texts.
  final BillsStrings strings;

  /// Called with the new count, or `null` while nobody may change it.
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(label)),
      _button('less', strings.less, Icons.remove, count - 1),
      _button('more', strings.more, Icons.add, count + 1),
    ],
  );

  Widget _button(String name, String tooltip, IconData icon, int next) =>
      control(
        '${id}_$name',
        (key) => IconButton(
          key: key,
          tooltip: '$tooltip: $label',
          onPressed: onChanged == null || next < min || next > max
              ? null
              : () => onChanged!(next),
          icon: Icon(icon),
        ),
      );
}

/// What to take, with a button for each way to pay it. While nobody knows what
/// became of the last payment, it only offers to send that one again.
class PaymentBar extends StatelessWidget {
  /// Creates the bar.
  const PaymentBar({
    required this.amount,
    required this.unanswered,
    required this.isBusy,
    required this.strings,
    required this.onPay,
    super.key,
  });

  /// What the next guest pays, or `null` if that is not clear yet.
  final Money? amount;

  /// The payment whose answer got lost, or `null`.
  final RecordPaymentRequest? unanswered;

  /// Whether to wait.
  final bool isBusy;

  /// The texts.
  final BillsStrings strings;

  /// Called with exactly what the waiter saw.
  final void Function(PaymentMethod method, Money amount) onPay;

  @override
  Widget build(BuildContext context) {
    final amount = this.amount;
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 8,
        children: [
          if (unanswered case RecordPaymentRequest(
            :final method,
            amount: final lost,
          )) ...[
            LiveText(strings.unknown(method, lost), id: 'unknown'),
            control(
              'pay_again_button',
              (key) => FilledButton(
                key: key,
                onPressed: isBusy ? null : () => onPay(method, lost),
                child: Text(strings.retry),
              ),
            ),
          ] else ...[
            Text(
              '${strings.toTake}: ${amount == null ? '–' : strings.price(amount)}',
              key: const ValueKey('tavern_bills_to_take'),
              style: textTheme.titleMedium,
            ),
            Row(
              spacing: 8,
              children: [
                for (final (method, icon) in const [
                  (PaymentMethod.cash, Icons.payments_outlined),
                  (PaymentMethod.card, Icons.credit_card),
                ])
                  Expanded(
                    child: control(
                      '${method.name}_button',
                      (key) => FilledButton.icon(
                        key: key,
                        onPressed: isBusy || amount == null
                            ? null
                            : () => onPay(method, amount),
                        icon: Icon(icon),
                        label: Text(strings.method(method)),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
