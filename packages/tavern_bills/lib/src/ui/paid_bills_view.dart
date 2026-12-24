import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bills_cubit.dart';
import '../cubit/paid_bills_cubit.dart';
import 'bill_controls.dart';
import 'bill_dialogs.dart';
import 'bills_strings.dart';
import 'refund_dialog.dart';

/// Shows the bills that are paid, to undo a payment or to record a refund.
/// Needs a [BillsCubit] above [context].
Future<void> showPaidBills(BuildContext context) {
  final bills = context.read<BillsCubit>();
  return showDialog(
    context: context,
    builder: (_) => BlocProvider(
      create: (_) {
        final paid = bills.paidBills();
        unawaited(paid.load());
        return paid;
      },
      child: const PaidBillsView(),
    ),
  );
}

/// The bills that are paid: on the whole screen of a phone, else in a dialog.
/// Needs a [PaidBillsCubit] above it.
class PaidBillsView extends StatefulWidget {
  /// Creates the view.
  const PaidBillsView({super.key});

  @override
  State<PaidBillsView> createState() => _PaidBillsViewState();
}

class _PaidBillsViewState extends State<PaidBillsView> {
  /// What became of the last change.
  String? _notice;
  bool _isError = false;

  /// Whether a payment is being undone. This stays open until then, because
  /// somebody has to see whether it worked.
  bool _isUndoing = false;

  Future<void> _undo(PaymentDto payment, BillsStrings strings) async {
    final bills = context.read<PaidBillsCubit>();
    if (!await confirmUndo(context, payment, isPaid: true) || !mounted) {
      return;
    }
    setState(() {
      _isUndoing = true;
      _notice = null;
    });
    final error = await bills.undo(payment);
    if (mounted) {
      setState(() {
        _isUndoing = false;
        _isError = error != null;
        _notice = error == null
            ? strings.reopened(payment.amount)
            : strings.explainReversal(error);
      });
    }
  }

  Future<void> _refund(PaymentDto payment) async {
    final bills = context.read<PaidBillsCubit>();
    setState(() => _notice = null);
    final notice = await showRefund(context, bills: bills, payment: payment);
    if (mounted) {
      setState(() {
        _isError = false;
        _notice = notice;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final cubit = context.read<PaidBillsCubit>();
    final state = context.watch<PaidBillsCubit>().state;
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    final textTheme = Theme.of(context).textTheme;
    final content = Column(
      mainAxisSize: isPhone ? .max : .min,
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(strings.paidBills, style: textTheme.titleLarge),
                ),
              ),
              control(
                'paid_refresh_button',
                (key) => IconButton(
                  key: key,
                  tooltip: strings.refresh,
                  onPressed: state.isBusy ? null : cubit.load,
                  icon: const Icon(Icons.refresh),
                ),
              ),
              control(
                'paid_close_button',
                (key) => IconButton(
                  key: key,
                  tooltip: strings.close,
                  onPressed: _isUndoing ? null : () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
        if (state.isBusy)
          LinearProgressIndicator(semanticsLabel: strings.loading),
        for (final text in [
          if (state.error != null) LiveText(strings.outdated, id: 'outdated'),
          if (_notice case final notice?)
            LiveText(notice, id: 'paid_notice', isError: _isError),
        ])
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: text,
          ),
        Flexible(
          fit: isPhone ? .tight : .loose,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              if (state.paid?.bills case [])
                Text(strings.noPaidBills, textAlign: .center),
              for (final bill in state.paid?.bills ?? const <PaidBillDto>[])
                _PaidBillCard(
                  key: ValueKey('paid bill ${bill.id}'),
                  bill: bill,
                  strings: strings,
                  onUndo: state.isBusy
                      ? null
                      : (payment) => unawaited(_undo(payment, strings)),
                  onRefund: state.isBusy
                      ? null
                      : (payment) => unawaited(_refund(payment)),
                ),
              if (state.paid?.hasMore ?? false)
                Center(
                  child: control(
                    'paid_more_button',
                    (key) => TextButton(
                      key: key,
                      onPressed: state.isBusy ? null : cubit.loadMore,
                      child: Text(strings.older),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return PopScope(
      canPop: !_isUndoing,
      child: isPhone
          ? Dialog.fullscreen(child: SafeArea(child: content))
          : Dialog(child: SizedBox(width: 560, child: content)),
    );
  }
}

class _PaidBillCard extends StatelessWidget {
  const _PaidBillCard({
    required this.bill,
    required this.strings,
    required this.onUndo,
    required this.onRefund,
    super.key,
  });

  final PaidBillDto bill;
  final BillsStrings strings;

  /// `null` while nobody may change anything.
  final ValueChanged<PaymentDto>? onUndo;
  final ValueChanged<PaymentDto>? onRefund;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card.outlined(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 4,
          children: [
            Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Text(
                    strings.guestTable(bill.table),
                    style: textTheme.titleMedium,
                  ),
                ),
                Text(strings.price(bill.total), style: textTheme.titleMedium),
              ],
            ),
            Text(strings.time(bill.closedAt), style: textTheme.bodySmall),
            for (final payment in bill.payments) ..._payment(payment),
          ],
        ),
      ),
    );
  }

  List<Widget> _payment(PaymentDto payment) => [
    const Divider(),
    Row(
      spacing: 16,
      children: [
        Expanded(child: Text(strings.method(payment.method))),
        Text(strings.price(payment.amount)),
      ],
    ),
    if (payment.refunded case final refunded?)
      Text(
        strings.refunded(refunded),
        key: ValueKey('tavern_bills_refunded_${payment.id}'),
      ),
    Wrap(
      alignment: .end,
      spacing: 8,
      children: [
        if (payment.canUndo)
          control(
            'undo_${payment.id}',
            (key) => TextButton(
              key: key,
              onPressed: onUndo == null ? null : () => onUndo!(payment),
              child: Text(strings.undo),
            ),
          ),
        if (payment.left.minorUnits > 0)
          control(
            'refund_${payment.id}',
            (key) => TextButton(
              key: key,
              onPressed: onRefund == null ? null : () => onRefund!(payment),
              child: Text(strings.refund),
            ),
          ),
      ],
    ),
  ];
}
