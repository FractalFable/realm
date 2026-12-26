import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'cash_controls.dart';
import 'cash_strings.dart';

/// Shows everything that [report] says, and offers to print it with [onPrint].
Future<void> showCashReport(
  BuildContext context,
  CashReportDto report, {
  required VoidCallback onPrint,
}) => showRealmDialog(
  context: context,
  builder: (context) {
    final strings = CashStrings.of(context);
    final CashReportDto(:takings, :difference, :note) = report;
    return RealmDialog(
      key: const ValueKey('tavern_cash_report_dialog'),
      title: Text(strings.report(report.id)),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Text(
              '${report.displayName ?? strings.noName}, '
              '${strings.time(report.createdAt)}',
            ),
            const RealmDivider(space: 24),
            AmountRow(strings.openingFloat, strings.price(report.openingFloat)),
            AmountRow(strings.cash, strings.price(takings.cash)),
            AmountRow(
              strings.expected,
              strings.price(report.expected),
              isStrong: true,
            ),
            AmountRow(strings.counted, strings.price(report.counted)),
            AmountRow(
              strings.difference,
              strings.differenceText(difference),
              id: 'report_difference',
              isStrong: true,
              isWrong: difference.minorUnits != 0,
            ),
            const RealmDivider(space: 24),
            AmountRow(strings.card, strings.price(takings.card)),
            for (final (label, back) in strings.givenBack(
              takings.cashBack,
              takings.cardBack,
            ))
              AmountRow(label, strings.price(back)),
            AmountRow(strings.payments, '${takings.payments}'),
            AmountRow(strings.span, strings.spanOf(takings)),
            if (report.scope == .everyone) ...[
              const RealmDivider(space: 24),
              PeopleTakings(takings, strings: strings),
            ],
            if (note != null) ...[const RealmDivider(space: 24), Text(note)],
          ],
        ),
      ),
      actions: [
        cashControl(
          'close_button',
          (key) => RealmButton.quiet(
            key: key,
            onPressed: () => Navigator.pop(context),
            child: Text(strings.close),
          ),
        ),
        cashControl(
          'print_button',
          (key) => RealmButton(
            key: key,
            icon: const Icon(RealmIcons.printer),
            onPressed: onPrint,
            child: Text(strings.print),
          ),
        ),
      ],
    );
  },
);

/// Who took how much.
class PeopleTakings extends StatelessWidget {
  /// Creates a list of everyone in [takings].
  const PeopleTakings(this.takings, {required this.strings, super.key});

  /// Whose payments.
  final TakingsDto takings;

  /// The texts.
  final CashStrings strings;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final person in takings.people)
        AmountRow(
          key: ValueKey('person ${person.accountId}'),
          person.displayName ?? strings.noName,
          [
            '${strings.cash}: ${strings.price(person.cash)}',
            '${strings.card}: ${strings.price(person.card)}',
            for (final (label, back) in strings.givenBack(
              person.cashBack,
              person.cardBack,
            ))
              '$label: ${strings.price(back)}',
          ].join('\n'),
        ),
    ],
  );
}
