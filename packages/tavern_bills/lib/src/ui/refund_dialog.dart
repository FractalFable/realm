import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/paid_bills_cubit.dart';
import '../repositories/bill_repository.dart';
import 'bill_controls.dart';
import 'bills_strings.dart';

/// Asks how much of [payment] a guest got back and why, and records it with
/// [bills]. Returns what to tell the waiter then, or `null` if nothing was
/// recorded.
Future<String?> showRefund(
  BuildContext context, {
  required PaidBillsCubit bills,
  required PaymentDto payment,
}) => showRealmDialog(
  context: context,
  canDismiss: false, // A stray tap would lose what is typed.
  builder: (_) => _RefundDialog(bills: bills, payment: payment),
);

class _RefundDialog extends StatefulWidget {
  const _RefundDialog({required this.bills, required this.payment});

  final PaidBillsCubit bills;
  final PaymentDto payment;

  @override
  State<_RefundDialog> createState() => _RefundDialogState();
}

class _RefundDialogState extends State<_RefundDialog> {
  late final _amount = TextEditingController(
    text: (_unanswered?.amount ?? widget.payment.left).decimalText,
  );
  late final _reason = TextEditingController(text: _unanswered?.reason);
  late PaymentMethod _method = _unanswered?.method ?? widget.payment.method;
  bool _isBusy = false;
  bool _wasChecked = false;

  /// The refund whose answer got lost. Until the server has answered, only this
  /// one is sent, so that it never counts twice. That goes on if somebody closes
  /// this and comes back.
  late RefundPaymentRequest? _unanswered = widget.bills.unansweredOf(
    widget.payment,
  );
  String? _problem;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  /// The payment as it is in the list now. A colleague can be faster.
  PaymentDto get _payment =>
      [
        for (final bill
            in widget.bills.state.paid?.bills ?? const <PaidBillDto>[])
          for (final payment in bill.payments)
            if (payment.id == widget.payment.id) payment,
      ].firstOrNull ??
      widget.payment;

  Money? get _money {
    final left = _payment.left;
    final money = Money.tryParse(_amount.text, currencyCode: left.currencyCode);
    return money != null &&
            money.minorUnits > 0 &&
            money.minorUnits <= left.minorUnits
        ? money
        : null;
  }

  /// What the waiter has typed, or `null` while something is wrong.
  RefundPaymentRequest? get _typed =>
      switch ((_money, normalizeRefundReason(_reason.text))) {
        (final amount?, final reason?) => RefundPaymentRequest(
          key: PaymentKey.random(),
          paymentId: widget.payment.id!,
          method: _method,
          amount: amount,
          reason: reason,
        ),
        _ => null,
      };

  Future<void> _save(BillsStrings strings) async {
    final request = _unanswered ?? _typed;
    if (request == null) {
      setState(() => _wasChecked = true);
      return;
    }
    setState(() {
      _isBusy = true;
      _problem = null;
    });
    final error = await widget.bills.refund(request);
    if (!mounted) {
      return;
    }
    if (error == null) {
      // The end of the session may have closed it already.
      if (ModalRoute.of(context)?.isCurrent ?? false) {
        Navigator.pop(
          context,
          strings.refundRecorded(request.method, request.amount),
        );
      }
      return;
    }
    setState(() {
      _isBusy = false;
      _unanswered = isRefusal(error) ? null : request;
      _problem = isRefusal(error) ? strings.explainReversal(error) : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final PaymentDto(:left, :method) = _payment;
    final canType = !_isBusy && _unanswered == null;
    return PopScope(
      canPop: !_isBusy,
      child: RealmDialog(
        title: Text(strings.refund),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            spacing: 12,
            children: [
              if (_unanswered == null) Text(strings.refundOf(method, left)),
              control(
                'refund_amount_field',
                (key) => RealmTextField(
                  key: key,
                  controller: _amount,
                  enabled: canType,
                  keyboardType: const .numberWithOptions(decimal: true),
                  label: strings.partAmount,
                  suffix: Text(left.currencyCode),
                  error: canType && _money == null
                      ? strings.wrongAmount(left)
                      : null,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              if (method.refundMethods.length > 1)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final way in method.refundMethods)
                      control(
                        'refund_${way.name}',
                        (key) => RealmChip(
                          key: key,
                          selected: way == _method,
                          onSelected: canType
                              ? (_) => setState(() => _method = way)
                              : null,
                          child: Text(strings.method(way)),
                        ),
                      ),
                  ],
                ),
              control(
                'refund_reason_field',
                (key) => RealmTextField(
                  key: key,
                  controller: _reason,
                  enabled: canType,
                  label: strings.reason,
                  helper: strings.reasonHint,
                  error:
                      _wasChecked && normalizeRefundReason(_reason.text) == null
                      ? strings.wrongReason
                      : null,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Text(strings.refundAdvice(_method)),
              Text(strings.refundReceipt),
              if (_problem ??
                      (_unanswered == null || _isBusy
                          ? null
                          : strings.refundUnknown)
                  case final problem?)
                LiveText(problem, id: 'refund_problem'),
            ],
          ),
        ),
        actions: [
          control(
            'refund_cancel_button',
            (key) => RealmButton.quiet(
              key: key,
              onPressed: _isBusy ? null : () => Navigator.pop(context),
              child: Text(_unanswered == null ? strings.cancel : strings.close),
            ),
          ),
          control(
            'refund_save_button',
            (key) => RealmButton(
              key: key,
              onPressed: _isBusy ? null : () => unawaited(_save(strings)),
              child: Text(
                _unanswered == null ? strings.refundSave : strings.retry,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
