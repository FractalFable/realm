import 'dart:async';

import 'package:material_ui/material_ui.dart';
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
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final serve = order.table.isTakeaway ? strings.handOver : strings.serve;
    final (next, label) = switch (order.status) {
      .placed => (OrderStatus.accepted, strings.accept),
      .accepted => (OrderStatus.ready, strings.markReady),
      _ => (OrderStatus.served, serve),
    };
    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: .start,
          spacing: 4,
          children: [
            Text(strings.table(order.table), style: textTheme.titleMedium),
            Text(
              [
                strings.order(order.number),
                strings.age(age),
                if (order.takenBy case final name?) strings.takenBy(name),
              ].join(', '),
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            for (final line in order.lines) ...[
              Text(
                '${line.quantity} × ${line.name.resolve(strings.name)}',
                style: textTheme.bodyLarge,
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
            if (order.note case final note?)
              Container(
                width: .infinity,
                margin: const EdgeInsets.symmetric(vertical: 4),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorScheme.tertiaryContainer,
                  borderRadius: .circular(8),
                ),
                child: Text(
                  note,
                  style: TextStyle(color: colorScheme.onTertiaryContainer),
                ),
              ),
            Text('${strings.total}: ${strings.price(order.total)}'),
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    identifier: 'tavern_board_next_${order.number}',
                    child: FilledButton(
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
                  child: PopupMenuButton<OrderStatus>(
                    key: ValueKey('tavern_board_more_${order.number}'),
                    enabled: !isMoving,
                    tooltip: '${strings.more}: ${strings.order(order.number)}',
                    onSelected: (status) => status == .cancelled
                        ? unawaited(_confirmCancel(context))
                        : onMove(status),
                    itemBuilder: (_) => [
                      // A drink that is poured at once never waits as ready.
                      if (next != .served)
                        PopupMenuItem(
                          key: const ValueKey('tavern_board_serve_item'),
                          value: .served,
                          child: Semantics(
                            identifier: 'tavern_board_serve_item',
                            child: Text(serve),
                          ),
                        ),
                      PopupMenuItem(
                        key: const ValueKey('tavern_board_cancel_item'),
                        value: .cancelled,
                        child: Semantics(
                          identifier: 'tavern_board_cancel_item',
                          child: Text(strings.cancelOrder),
                        ),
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
    final isSure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${strings.cancelOrder}: ${strings.order(order.number)}'),
        content: Text(strings.cancelQuestion),
        actions: [
          Semantics(
            identifier: 'tavern_board_keep_button',
            child: TextButton(
              key: const ValueKey('tavern_board_keep_button'),
              onPressed: () => Navigator.pop(context, false),
              child: Text(strings.keep),
            ),
          ),
          Semantics(
            identifier: 'tavern_board_cancel_button',
            child: FilledButton(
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
