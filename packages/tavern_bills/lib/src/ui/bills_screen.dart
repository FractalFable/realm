import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bills_cubit.dart';
import 'bill_controls.dart';
import 'bill_view.dart';
import 'bills_strings.dart';

/// Every open bill. Needs a [BillsCubit] above it.
class BillsScreen extends StatelessWidget {
  /// Creates the screen.
  const BillsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    return BlocBuilder<BillsCubit, BillsState>(
      builder: (context, state) => Column(
        crossAxisAlignment: .stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              strings.title,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 8),
          if (state.open != null && (state.error != null || !state.isLive))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LiveText(
                state.error == null ? strings.offline : strings.outdated,
                id: 'connection',
              ),
            ),
          for (final payment in state.lost)
            Padding(
              key: ValueKey(payment.request.key),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: LiveText(strings.notRecorded(payment), id: 'lost'),
                  ),
                  control(
                    'dismiss_button',
                    (key) => TextButton(
                      key: key,
                      onPressed: () =>
                          context.read<BillsCubit>().dismiss(payment),
                      child: Text(strings.understood),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(child: _body(context, state, strings)),
        ],
      ),
    );
  }

  Widget _body(BuildContext context, BillsState state, BillsStrings strings) =>
      switch (state.open?.bills) {
        null when state.error != null => Center(
          child: Column(
            mainAxisSize: .min,
            spacing: 16,
            children: [
              Text(strings.explain(state.error!), textAlign: .center),
              control(
                'retry_button',
                (key) => FilledButton(
                  key: key,
                  onPressed: context.read<BillsCubit>().refresh,
                  child: Text(strings.retry),
                ),
              ),
            ],
          ),
        ),
        null => Center(
          child: CircularProgressIndicator(semanticsLabel: strings.loading),
        ),
        [] => Center(child: Text(strings.empty, textAlign: .center)),
        final bills => LayoutBuilder(
          builder: (context, constraints) {
            const space = 8.0;
            final columns = (constraints.maxWidth ~/ 300).clamp(1, 4);
            final width =
                (constraints.maxWidth - space * (columns - 1)) / columns;
            return SingleChildScrollView(
              child: Wrap(
                spacing: space,
                runSpacing: space,
                children: [
                  for (final bill in bills)
                    SizedBox(
                      key: ValueKey('bill ${bill.id}'),
                      width: width.floorToDouble(),
                      child: _BillCard(
                        bill: bill,
                        isUnclear: state.unanswered.containsKey(bill.id),
                        strings: strings,
                        onOpen: () => unawaited(_open(context, bill, strings)),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      };

  Future<void> _open(
    BuildContext context,
    BillDto bill,
    BillsStrings strings,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final message = await showBill(context, bill);
    if (message != null && messenger.mounted) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }
}

class _BillCard extends StatelessWidget {
  const _BillCard({
    required this.bill,
    required this.isUnclear,
    required this.strings,
    required this.onOpen,
  });

  final BillDto bill;
  final bool isUnclear;
  final BillsStrings strings;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    return Card.outlined(
      margin: .zero,
      clipBehavior: .antiAlias,
      child: control(
        'open_${bill.table.table.name}',
        (key) => InkWell(
          key: key,
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: .start,
              children: [
                Text(strings.table(bill.table), style: textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(strings.due, style: textTheme.bodySmall),
                Text(strings.price(bill.due), style: textTheme.headlineMedium),
                if (bill.payments.isNotEmpty) Text(strings.ofTotal(bill.total)),
                const SizedBox(height: 8),
                Text(strings.orders(bill.orders.length)),
                if (isUnclear)
                  Text(
                    strings.unclear,
                    style: TextStyle(color: colorScheme.error),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
