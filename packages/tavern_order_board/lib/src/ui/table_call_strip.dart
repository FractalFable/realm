import 'package:material_ui/material_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'board_strings.dart';

/// The guests who want somebody to come to their table, oldest first. Takes no
/// space without calls.
class TableCallStrip extends StatelessWidget {
  /// Creates a strip of [calls].
  const TableCallStrip({
    required this.calls,
    required this.now,
    required this.finishing,
    required this.strings,
    required this.onDone,
    this.isInList = false,
    super.key,
  });

  /// Whether it scrolls with what is around it, and so shows all calls.
  final bool isInList;

  /// The open calls.
  final List<TableCallDto> calls;

  /// For how long ago they came in.
  final DateTime now;

  /// The ids of those that are being finished right now.
  final Set<String> finishing;

  /// The texts.
  final BoardStrings strings;

  /// Called with the call that somebody has looked after.
  final ValueChanged<TableCallDto> onDone;

  @override
  Widget build(BuildContext context) {
    if (calls.isEmpty) {
      return const SizedBox.shrink();
    }
    final cards = Wrap(
      spacing: 8,
      children: [
        for (final call in calls)
          _CallCard(
            key: ValueKey('tavern_calls_${call.id}'),
            call: call,
            age: now.difference(call.calledAt),
            onDone: finishing.contains(call.id) ? null : () => onDone(call),
            strings: strings,
          ),
      ],
    );
    return isInList
        ? cards
        : ConstrainedBox(
            // However many call, the orders stay in sight.
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.35,
            ),
            child: SingleChildScrollView(
              key: const ValueKey('tavern_calls_strip'),
              child: cards,
            ),
          );
  }
}

class _CallCard extends StatelessWidget {
  const _CallCard({
    required this.call,
    required this.age,
    required this.onDone,
    required this.strings,
    super.key,
  });

  final TableCallDto call;
  final Duration age;

  /// `null` while the call is being finished.
  final VoidCallback? onDone;
  final BoardStrings strings;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:textTheme, :colorScheme) = Theme.of(context);
    final onCard = colorScheme.onSecondaryContainer;
    final table = strings.table(call.table);
    final wish = strings.call(call.kind);
    final id = 'tavern_calls_done_${call.table.name}_${call.kind.name}';
    return Card.filled(
      color: colorScheme.secondaryContainer,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              Icon(switch (call.kind) {
                .waiter => Icons.room_service_outlined,
                .bill => Icons.payments_outlined,
              }, color: onCard),
              Flexible(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      table,
                      style: textTheme.titleMedium?.copyWith(color: onCard),
                    ),
                    Text(
                      '$wish, ${strings.age(age)}',
                      style: textTheme.bodyMedium?.copyWith(color: onCard),
                    ),
                  ],
                ),
              ),
              Semantics(
                identifier: id,
                child: FilledButton(
                  key: ValueKey(id),
                  onPressed: onDone,
                  child: Text(
                    strings.done,
                    semanticsLabel: '${strings.done}: $table, $wish',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
