import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../cubit/my_orders_cubit.dart';
import 'order_notices_card.dart';
import 'order_strings.dart';

/// Says how the guest's newest order is doing, and opens all of them. Takes no
/// space without orders. Needs a [MyOrdersCubit] above the app's navigator.
class MyOrdersBar extends StatelessWidget {
  /// Creates the bar in the language [languageCode].
  const MyOrdersBar({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(languageCode);
    final colors = context.colors;
    return BlocBuilder<MyOrdersCubit, List<OrderDto>>(
      builder: (context, orders) => orders.isEmpty
          ? const SizedBox.shrink()
          : Semantics(
              identifier: 'tavern_order_mine_button',
              child: ColoredBox(
                color: colors.leafSoft,
                child: RealmTile(
                  key: const ValueKey('tavern_order_mine_button'),
                  color: colors.onLeafSoft,
                  leading: const Icon(RealmIcons.receiptFilled),
                  title: Text(
                    '${strings.order(orders.first.number)}: '
                    '${strings.status(orders.first)}',
                  ),
                  trailing: const Icon(RealmIcons.chevronRight),
                  onPressed: () => Navigator.of(context).push(
                    RealmPageRoute<void>(
                      builder: (_) => MyOrdersPage(languageCode: languageCode),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Everything the guest ordered, newest first. Needs a [MyOrdersCubit] and an
/// `OrderNoticesCubit` above it.
class MyOrdersPage extends StatelessWidget {
  /// Creates the page in the language [languageCode].
  const MyOrdersPage({required this.languageCode, super.key});

  /// Language of the texts, such as `sl`.
  final String languageCode;

  @override
  Widget build(BuildContext context) {
    final strings = OrderStrings.fromCode(languageCode);
    return RealmPage(
      topBar: RealmTopBar(title: Text(strings.myOrders)),
      child: BlocBuilder<MyOrdersCubit, List<OrderDto>>(
        builder: (context, orders) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              key: const ValueKey('tavern_order_mine_list'),
              padding: const EdgeInsets.all(16),
              children: [
                OrderNoticesCard(languageCode: languageCode),
                for (final order in orders)
                  _OrderCard(
                    key: ValueKey('tavern_order_${order.id}'),
                    order: order,
                    strings: strings,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.strings, super.key});

  final OrderDto order;
  final OrderStrings strings;

  @override
  Widget build(BuildContext context) {
    final texts = context.texts;
    return RealmCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 4,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                '${strings.order(order.number)}: '
                '${strings.status(order)}',
                style: texts.name,
              ),
            ),
            Text(strings.table(order.table), style: texts.small),
            for (final line in order.lines) ...[
              Text('${line.quantity} × ${line.name.resolve(strings.name)}'),
              if (line.options.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: Text(
                    [
                      for (final option in line.options)
                        option.resolve(strings.name),
                    ].join(', '),
                    style: texts.small,
                  ),
                ),
            ],
            for (final line in order.removed)
              Text(strings.removed(line), style: texts.small),
            if (order.note case final note?) Text(note, style: texts.small),
            Text('${strings.total}: ${strings.price(order.total)}'),
          ],
        ),
      ),
    );
  }
}
