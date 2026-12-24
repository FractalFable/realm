import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/bills_cubit.dart';
import 'bill_controls.dart';
import 'bills_strings.dart';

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

  void _follow(BuildContext context, BillsState state) {
    if (state.bill(_bill.id) case final bill?) {
      setState(() => _bill = bill);
    } else {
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

  @override
  Widget build(BuildContext context) {
    final strings = BillsStrings.of(context);
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    final state = context.watch<BillsCubit>().state;
    final content = Column(
      mainAxisSize: isPhone ? .max : .min,
      crossAxisAlignment: .stretch,
      children: [
        _header(context, strings),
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
        const SizedBox(height: 16),
      ],
    );
    return BlocListener<BillsCubit, BillsState>(
      listener: _follow,
      child: isPhone
          ? Dialog.fullscreen(child: SafeArea(child: content))
          : Dialog(child: SizedBox(width: 560, child: content)),
    );
  }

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
            onPressed: _close,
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
      if (state.error != null) LiveText(strings.outdated, id: 'outdated'),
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
      for (final order in _bill.orders) ..._order(context, order, strings),
      const Divider(),
      _row(strings.total, _bill.total, strings, style: textTheme.titleMedium),
      for (final payment in _bill.payments)
        _row(
          strings.method(payment.method),
          payment.amount,
          strings,
          sign: '−',
        ),
    ];
  }

  List<Widget> _order(
    BuildContext context,
    OrderDto order,
    BillsStrings strings,
  ) => [
    const Divider(),
    Text(
      [
        strings.order(order.number),
        if (order.status != .served) strings.notServed,
      ].join(', '),
      style: Theme.of(context).textTheme.titleSmall,
    ),
    for (final line in order.lines)
      _row(
        '${line.quantity} × ${line.name.resolve(strings.name)}',
        line.price,
        strings,
      ),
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

extension on OrderLineDto {
  /// What all of this line costs.
  Money get price => Money(
    minorUnits: unitPrice.minorUnits * quantity,
    currencyCode: unitPrice.currencyCode,
  );
}
