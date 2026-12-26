import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bill_cubit.dart';
import 'order_strings.dart';

/// Says what the table has to pay or how a payment is doing, and opens the
/// bill. Takes no space without either. Needs a [BillCubit] above the app's
/// navigator.
class BillBar extends StatelessWidget {
  /// Creates the bar in the language [languageCode].
  const BillBar({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(languageCode);
    final colors = context.colors;
    return BlocBuilder<BillCubit, BillState>(
      builder: (context, state) {
        final bill = state.bill;
        final isDue = state.isDue;
        if (bill == null || !isDue && bill.onlinePayment == null) {
          return const SizedBox.shrink();
        }
        final payment = strings.payment(bill);
        return MergeSemantics(
          // Without this, news would have no text of its own to read out.
          child: Semantics(
            identifier: 'tavern_order_bill_button',
            liveRegion: true,
            child: ColoredBox(
              color: colors.emberSoft,
              child: RealmTile(
                key: const ValueKey('tavern_order_bill_button'),
                color: colors.onEmberSoft,
                leading: Icon(
                  isDue ? RealmIcons.creditCard : RealmIcons.checkCircleFilled,
                ),
                title: Text(
                  isDue
                      ? '${strings.payOnline}: ${strings.price(bill.due)}'
                      : payment!,
                ),
                subtitle: isDue && payment != null ? Text(payment) : null,
                trailing: const Icon(RealmIcons.chevronRight),
                onPressed: () {
                  unawaited(context.read<BillCubit>().refresh());
                  Navigator.of(context).push(
                    RealmPageRoute<void>(
                      builder: (_) => BillPage(languageCode: languageCode),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The bill of the whole table or the takeaway order, and a way to pay it. Needs a [BillCubit] above
/// it.
class BillPage extends StatefulWidget {
  /// Creates the page in the language [languageCode].
  const BillPage({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  State<BillPage> createState() => _BillPageState();
}

class _BillPageState extends State<BillPage> {
  final _email = TextEditingController();
  bool _hasTried = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  void _pay() {
    setState(() => _hasTried = true);
    if (BillCubit.emailIn(_email.text) == null) {
      return;
    }
    unawaited(
      context.read<BillCubit>().pay(
        email: _email.text,
        languageCode: widget.languageCode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(widget.languageCode);
    return RealmPage(
      topBar: RealmTopBar(title: Text(strings.bill)),
      child: BlocBuilder<BillCubit, BillState>(
        builder: (context, state) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              key: const ValueKey('tavern_order_bill_list'),
              padding: const EdgeInsets.all(16),
              children: switch (state.bill) {
                null => [Text(strings.noBill, textAlign: .center)],
                final bill => _bill(bill, state, strings),
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _bill(GuestBillDto bill, BillState state, OrderStrings strings) {
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final payment = strings.payment(bill);
    final hasBadEmail = _hasTried && BillCubit.emailIn(_email.text) == null;
    return [
      if (payment != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Semantics(
            liveRegion: true,
            child: Text(
              payment,
              key: const ValueKey('tavern_order_payment_status'),
              style: texts.name,
            ),
          ),
        ),
      if (state.isDue) ...[
        Text(bill.isTakeaway ? strings.wholeOrder : strings.wholeTable),
        const SizedBox(height: 16),
        if (bill.due != bill.total)
          Text('${strings.total}: ${strings.price(bill.total)}'),
        Text(
          '${strings.due}: ${strings.price(bill.due)}',
          key: const ValueKey('tavern_order_due'),
          style: texts.name.copyWith(fontSize: 21),
        ),
        const SizedBox(height: 16),
        Semantics(
          identifier: 'tavern_order_email_field',
          child: RealmTextField(
            key: const ValueKey('tavern_order_email_field'),
            controller: _email,
            enabled: !state.isStarting,
            keyboardType: .emailAddress,
            autofillHints: const [AutofillHints.email],
            autocorrect: false,
            label: strings.email,
            helper: strings.emailUse,
            error: hasBadEmail ? strings.badEmail : null,
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _pay(),
          ),
        ),
        if (state.error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                strings.explainPayment(error),
                key: const ValueKey('tavern_order_payment_message'),
                style: TextStyle(color: colors.danger),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Semantics(
          identifier: 'tavern_order_pay_button',
          child: RealmButton(
            key: const ValueKey('tavern_order_pay_button'),
            onPressed: state.canPay ? _pay : null,
            child: state.isStarting
                ? SizedBox.square(
                    dimension: 20,
                    child: RealmSpinner(semanticsLabel: strings.openingPayment),
                  )
                : Text(state.isWaiting ? strings.payAgain : strings.payOnline),
          ),
        ),
      ],
    ];
  }
}
