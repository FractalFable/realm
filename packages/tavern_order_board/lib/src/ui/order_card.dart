import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'board_strings.dart';

/// One order on the board, with what can happen to it next.
class OrderCard extends StatelessWidget {
  /// Creates a card for [order].
  const OrderCard({
    required this.order,
    required this.age,
    required this.isMoving,
    required this.strings,
    required this.onMove,
    super.key,
  });

  /// The order.
  final OrderDto order;

  /// How long ago it came in.
  final Duration age;

  /// Whether it is being moved on right now.
  final bool isMoving;

  /// The texts.
  final BoardStrings strings;

  /// Called with the status that the waiter chose.
  final ValueChanged<OrderStatus> onMove;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final serve = order.table.isTakeaway ? strings.handOver : strings.serve;
    final (next, label) = switch (order.status) {
      .placed => (OrderStatus.accepted, strings.accept),
      .accepted => (OrderStatus.ready, strings.markReady),
      _ => (OrderStatus.served, serve),
    };
    return RealmCard(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 4,
          children: [
            Text(strings.table(order.table), style: texts.name),
            Text(
              [
                strings.order(order.number),
                strings.age(age),
                if (order.takenBy case final name?) strings.takenBy(name),
              ].join(', '),
              style: texts.small,
            ),
            const SizedBox(height: 4),
            for (final line in order.lines) ...[
              Text(
                '${line.quantity} × ${line.name.resolve(strings.name)}',
                style: texts.body,
              ),
              if (line.options.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 24),
                  child: Text(
                    [
                      for (final option in line.options)
                        option.resolve(strings.name),
                    ].join(', '),
                  ),
                ),
            ],
            // Whoever is making it has to see that, and not only a lower number.
            for (final line in order.removed)
              Text(
                strings.removed(line),
                style: texts.small.copyWith(color: colors.danger),
              ),
            if (order.note case final note?)
              Container(
                width: .infinity,
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.emberSoft,
                  borderRadius: .circular(8),
                ),
                child: Text(note, style: TextStyle(color: colors.onEmberSoft)),
              ),
            Text('${strings.total}: ${strings.price(order.total)}'),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    identifier: 'tavern_board_next_${order.number}',
                    child: RealmButton(
                      key: ValueKey('tavern_board_next_${order.number}'),
                      onPressed: isMoving ? null : () => onMove(next),
                      child: Text(
                        label,
                        semanticsLabel:
                            '$label: ${strings.order(order.number)}',
                      ),
                    ),
                  ),
                ),
                Semantics(
                  identifier: 'tavern_board_more_${order.number}',
                  child: RealmMenuButton<OrderStatus>(
                    key: ValueKey('tavern_board_more_${order.number}'),
                    tooltip: '${strings.more}: ${strings.order(order.number)}',
                    onSelected: !isMoving
                        ? (status) => status == .cancelled
                              ? unawaited(_confirmCancel(context))
                              : onMove(status)
                        : null,
                    options: [
                      // A drink that is poured at once never waits as ready.
                      if (next != .served)
                        RealmOption(
                          key: const ValueKey('tavern_board_serve_item'),
                          value: .served,
                          identifier: 'tavern_board_serve_item',
                          child: Text(serve),
                        ),
                      RealmOption(
                        key: const ValueKey('tavern_board_cancel_item'),
                        value: .cancelled,
                        identifier: 'tavern_board_cancel_item',
                        child: Text(strings.cancelOrder),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmCancel(BuildContext context) async {
    final isSure = await showRealmDialog<bool>(
      context: context,
      builder: (context) => RealmDialog(
        title: Text('${strings.cancelOrder}: ${strings.order(order.number)}'),
        content: Text(strings.cancelQuestion),
        actions: [
          Semantics(
            identifier: 'tavern_board_keep_button',
            child: RealmButton.quiet(
              key: const ValueKey('tavern_board_keep_button'),
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings.keep),
            ),
          ),
          Semantics(
            identifier: 'tavern_board_cancel_button',
            child: RealmButton(
              key: const ValueKey('tavern_board_cancel_button'),
              onPressed: () => Navigator.pop(context, true),
              child: Text(strings.cancelOrder),
            ),
          ),
        ],
      ),
    );
    if (isSure ?? false) {
      onMove(.cancelled);
    }
  }
}
