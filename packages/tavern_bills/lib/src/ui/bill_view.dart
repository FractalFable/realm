import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bills_cubit.dart';
import 'bill_controls.dart';
import 'bill_dialogs.dart';
import 'bills_strings.dart';
import 'part_choice.dart';
import 'payment_controls.dart';

/// Shows [bill] until the waiter closes it or it is no longer open. Returns
/// what to tell the waiter then, or `null`.
Future<String?> showBill(BuildContext context, BillDto bill) {
  final cubit = context.read<BillsCubit>();
  return showDialog(
    context: context,
    barrierDismissible: false, // A stray tap would lose what is chosen.
    builder: (_) => BlocProvider.value(value: cubit, child: BillView(bill)),
  );
}

/// One open bill: on the whole screen of a phone, else in a dialog.
class BillView extends StatefulWidget {
  /// Creates the view of [bill], which then follows the [BillsCubit] above it.
  const BillView(this.bill, {super.key});

  /// The bill as it was when the waiter opened it.
  final BillDto bill;

  @override
  State<BillView> createState() => _BillViewState();
}

class _BillViewState extends State<BillView> {
  /// The bill as it is now, or as it was last.
  late BillDto _bill = widget.bill;

  PartChoice _choice = const PartChoice();
  final _amount = TextEditingController();

  /// Whether this view waits for the answer to a change.
  bool _isActing = false;

  /// What became of the last change.
  String? _notice;
  bool _isError = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _follow(BuildContext context, BillsState state) {
    if (state.bill(_bill.id) case final bill?) {
      setState(() => _bill = bill);
    } else if (!_isActing) {
      // Otherwise the change that is on its way knows better what to say.
      _close(BillsStrings.of(context).gone);
    }
  }

  /// Closes this and whatever asks something on top of it.
  void _close([String? message]) {
    final route = ModalRoute.of(context);
    // The end of the session may have closed it already.
    if (route != null && route.isActive) {
      Navigator.of(context)
        ..popUntil((other) => other == route)
        ..pop(message);
    }
  }

  /// Makes a change with [act], and then tells the waiter what it returns.
  Future<void> _run(Future<_Outcome> Function(BillsCubit bills) act) async {
    if (_isActing) {
      return;
    }
    setState(() {
      _isActing = true;
      _notice = null;
    });
    final bills = context.read<BillsCubit>();
    final outcome = await act(bills);
    if (!mounted) {
      return;
    }
    final isGone = bills.state.bill(_bill.id) == null;
    setState(() {
      _isActing = false;
      _notice = outcome.text;
      _isError = outcome.isError;
    });
    if (outcome.closes || isGone) {
      _close(
        isGone && outcome.isError
            ? BillsStrings.of(context).gone
            : outcome.text,
      );
    }
  }

  /// Takes exactly [amount], which the waiter has seen. If the bill changes
  /// meanwhile and less is due, the server refuses it.
  Future<void> _pay(
    PaymentMethod method,
    Money amount, {
    required bool isAgain,
  }) async {
    if (!isAgain) {
      final isSure = await confirmPayment(
        context,
        method: method,
        amount: amount,
      );
      if (!isSure || !mounted) {
        return;
      }
    }
    final strings = BillsStrings.of(context);
    await _run((bills) async {
      final result = await bills.pay(_bill, method, amount);
      if (result is PaymentRecorded && mounted) {
        setState(() => _choice = _choice.next());
        _amount.clear();
      }
      return (
        text: switch (result) {
          PaymentRecorded(:final request) => strings.recorded(
            request.method,
            request.amount,
          ),
          PaymentRefused(:final error) => strings.explain(error),
          PaymentUnanswered() || null => null, // The payment bar explains it.
        },
        isError: result is! PaymentRecorded,
        closes: false,
      );
    });
  }

  /// Undoes [payment], which never happened.
  Future<void> _undo(PaymentDto payment) async {
    if (!await confirmUndo(context, payment, isPaid: false) || !mounted) {
      return;
    }
    final strings = BillsStrings.of(context);
    await _run((bills) async {
      final error = await bills.undo(_bill, payment);
      return (
        text: error == null
            ? strings.undone(payment.amount)
            : strings.explainReversal(error),
        isError: error != null,
        closes: false,
      );
    });
  }

  /// Moves [order], or the whole bill.
  Future<void> _move([OrderDto? order]) async {
    final strings = BillsStrings.of(context);
    final table = await pickTable(
      context,
      title: order == null
          ? strings.moveBill
          : '${strings.moveOrder}: ${strings.order(order.number)}',
      bills: context.read<BillsCubit>(),
      from: _bill.table,
    );
    if (table == null || !mounted) {
      return;
    }
    if (order != null && !_bill.orders.any((other) => other.id == order.id)) {
      // A colleague was faster while this one looked for the table.
      setState(() {
        _notice = strings.changed;
        _isError = true;
      });
      return;
    }
    final from = strings.table(_bill.table);
    await _run((bills) async {
      final error = order == null
          ? await bills.moveBill(_bill, table)
          : await bills.moveOrder(_bill, order, table);
      if (error != null) {
        return (
          text: strings.explainMove(error, isOrder: order != null),
          isError: true,
          closes: false,
        );
      }
      final what = order == null ? from : strings.order(order.number);
      return (
        text: strings.moved(what, table),
        isError: false,
        closes: order == null,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    final state = context.watch<BillsCubit>().state;
    final unanswered = state.unanswered[_bill.id];
    final content = Column(
      mainAxisSize: isPhone ? .max : .min,
      crossAxisAlignment: .stretch,
      children: [
        _header(context, strings),
        if (_isActing) LinearProgressIndicator(semanticsLabel: strings.loading),
        // Not in the list below, where they could be out of sight.
        for (final text in [
          if (state.error != null)
            Row(
              children: [
                Expanded(child: LiveText(strings.outdated, id: 'outdated')),
                control(
                  'refresh_button',
                  (key) => TextButton(
                    key: key,
                    onPressed: context.read<BillsCubit>().refresh,
                    child: Text(strings.retry),
                  ),
                ),
              ],
            ),
          if (_bill.isPayingOnline)
            LiveText(strings.payingOnlineAdvice, id: 'paying_online'),
          if (_notice case final notice?)
            LiveText(notice, id: 'notice', isError: _isError),
        ])
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: text,
          ),
        Flexible(
          fit: isPhone ? .tight : .loose,
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              crossAxisAlignment: .stretch,
              children: _details(context, state, strings),
            ),
          ),
        ),
        if (_bill.due.minorUnits > 0 || unanswered != null)
          PaymentBar(
            // Not from a bill that is out of date: a share of the old rest
            // would be too much.
            amount: state.error == null ? _choice.of(_bill) : null,
            unanswered: unanswered,
            isBusy: _isActing,
            strings: strings,
            onPay: (method, amount) =>
                unawaited(_pay(method, amount, isAgain: unanswered != null)),
          ),
        const SizedBox(height: 16),
      ],
    );
    return BlocListener<BillsCubit, BillsState>(
      listener: _follow,
      child: PopScope(
        canPop: !_isActing,
        child: isPhone
            ? Dialog.fullscreen(child: SafeArea(child: content))
            : Dialog(child: SizedBox(width: 560, child: content)),
      ),
    );
  }

  void _choose(PartChoice choice) => setState(() => _choice = choice);

  /// A takeaway order is at no table, so there is none to move it from.
  bool get _canMove => !_bill.table.table.isTakeaway;

  /// Whether there is something to pay, and no payment to settle before that.
  bool _canChoose(BillsState state) =>
      _bill.due.minorUnits > 0 && !state.unanswered.containsKey(_bill.id);

  Widget _header(BuildContext context, BillsStrings strings) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              strings.table(_bill.table),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ),
        control(
          'close_button',
          (key) => IconButton(
            key: key,
            tooltip: strings.close,
            onPressed: _isActing ? null : _close,
            icon: const Icon(Icons.close),
          ),
        ),
      ],
    ),
  );

  List<Widget> _details(
    BuildContext context,
    BillsState state,
    BillsStrings strings,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return [
      Text(strings.due, style: textTheme.bodySmall),
      Text(
        strings.price(_bill.due),
        key: const ValueKey('tavern_bills_due'),
        style: textTheme.headlineMedium,
      ),
      if (_bill.orders.any((order) => order.status != .served))
        Text(
          strings.someNotServed,
          key: const ValueKey('tavern_bills_not_served'),
        ),
      if (_canChoose(state)) ...[
        const SizedBox(height: 8),
        PartPicker(
          bill: _bill,
          choice: _choice,
          amount: _amount,
          strings: strings,
          onChanged: _isActing ? null : _choose,
        ),
      ],
      for (final order in _bill.orders)
        ..._order(context, state, order, strings),
      const Divider(),
      _row(strings.total, _bill.total, strings, style: textTheme.titleMedium),
      for (final payment in _bill.payments) ...[
        _row(
          strings.method(payment.method),
          payment.amount,
          strings,
          sign: '−',
        ),
        if (payment.canUndo)
          Align(
            alignment: .centerRight,
            child: control(
              'undo_${payment.id}',
              (key) => TextButton(
                key: key,
                onPressed: _isActing ? null : () => unawaited(_undo(payment)),
                child: Text(strings.undo),
              ),
            ),
          ),
      ],
      const SizedBox(height: 16),
      if (_canMove)
        control(
          'move_button',
          (key) => OutlinedButton.icon(
            key: key,
            onPressed: _isActing ? null : () => unawaited(_move()),
            icon: const Icon(Icons.drive_file_move_outlined),
            label: Text(strings.moveBill),
          ),
        ),
    ];
  }

  List<Widget> _order(
    BuildContext context,
    BillsState state,
    OrderDto order,
    BillsStrings strings,
  ) => [
    const Divider(),
    Row(
      children: [
        Expanded(
          child: Text(
            [
              strings.order(order.number),
              if (order.status != .served) strings.notServed,
            ].join(', '),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        if (_canMove)
          control(
            'move_order_${order.number}',
            (key) => IconButton(
              key: key,
              tooltip: '${strings.moveOrder}: ${strings.order(order.number)}',
              onPressed: _isActing ? null : () => unawaited(_move(order)),
              icon: const Icon(Icons.drive_file_move_outlined),
            ),
          ),
      ],
    ),
    for (final (index, line) in order.lines.indexed) ...[
      _row(
        [
          '${line.quantity} × ${line.name.resolve(strings.name)}',
          if (line.options.isNotEmpty)
            [for (final option in line.options) option.resolve(strings.name)]
                .join(', '),
        ].join('\n'),
        line.price,
        strings,
      ),
      if (_choice.mode == .lines && _canChoose(state))
        CountStepper(
          id: 'pick_${order.number}_$index',
          label: strings.picked(
            line.name.resolve(strings.name),
            _choice.pickedOf(order, index),
            line.quantity,
          ),
          count: _choice.pickedOf(order, index),
          min: 0,
          max: line.quantity,
          strings: strings,
          onChanged: _isActing
              ? null
              : (count) => _choose(
                  _choice.copyWith(
                    picked: {..._choice.picked, (order.id, index): count},
                  ),
                ),
        ),
    ],
  ];

  Widget _row(
    String label,
    Money amount,
    BillsStrings strings, {
    TextStyle? style,
    String sign = '',
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      spacing: 16,
      children: [
        Expanded(child: Text(label, style: style)),
        Text('$sign${strings.price(amount)}', style: style),
      ],
    ),
  );
}

/// What to tell the waiter after a change, and whether the view then closes.
typedef _Outcome = ({String? text, bool isError, bool closes});

extension on OrderLineDto {
  /// What all of this line costs.
  Money get price => Money(
    minorUnits: unitPrice.minorUnits * quantity,
    currencyCode: unitPrice.currencyCode,
  );
}
