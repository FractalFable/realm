import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import 'tickets_strings.dart';

/// One ticket, large enough to read from a few steps away.
class TicketCard extends StatelessWidget {
  /// Creates a card for [ticket].
  const TicketCard({
    required this.ticket,
    required this.wait,
    required this.isLate,
    required this.strings,
    required this.onDone,
    required this.onOpenRecipe,
    super.key,
  });

  /// What to make.
  final TicketDto ticket;

  /// How long the guest has waited.
  final Duration wait;

  /// Whether that is too long.
  final bool isLate;

  /// The texts.
  final TicketsStrings strings;

  /// Called when it is made, or `null` while that is on its way.
  final VoidCallback? onDone;

  /// Called to read how to make a line that has a recipe.
  final ValueChanged<TicketLineDto> onOpenRecipe;

  @override
  Widget build(BuildContext context) {
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final (background, foreground) = isLate
        ? (colors.dangerSoft, colors.onDangerSoft)
        : (colors.sunken, colors.inkSoft);
    final id = 'tavern_tickets_done_${ticket.number}';
    return RealmCard(
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          ColoredBox(
            color: background,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: Text(
                      strings.table(ticket.table),
                      style: texts.figure.copyWith(color: foreground),
                    ),
                  ),
                  if (isLate)
                    Icon(
                      RealmIcons.hourglassMedium,
                      color: foreground,
                      semanticLabel: strings.late,
                    ),
                  Text(
                    strings.wait(wait),
                    style: texts.name.copyWith(color: foreground),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: .stretch,
              spacing: 8,
              children: [
                Text(strings.order(ticket.number), style: texts.body),
                for (final (index, line) in ticket.lines.indexed)
                  _line(context, index, line),
                if (ticket.note case final note?)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.emberSoft,
                      borderRadius: .circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        note,
                        style: texts.body.copyWith(color: colors.onEmberSoft),
                      ),
                    ),
                  ),
                Semantics(
                  identifier: id,
                  // Large, since it is hit in a hurry.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: RealmButton(
                      key: ValueKey(id),
                      onPressed: onDone,
                      child: Text(
                        strings.done,
                        semanticsLabel:
                            '${strings.done}: ${strings.order(ticket.number)}',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _line(BuildContext context, int index, TicketLineDto line) {
    final RealmStyle(:texts, :colors) = RealmStyle.of(context);
    final text = Column(
      crossAxisAlignment: .start,
      children: [
        Text(
          '${line.quantity} × ${line.name.resolve(strings.name)}',
          style: texts.figure,
        ),
        // Each on its own line, because nobody may miss one.
        for (final option in line.options)
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text('+ ${option.resolve(strings.name)}', style: texts.name),
          ),
      ],
    );
    if (!line.hasRecipe) {
      return text;
    }
    // An item can be on a ticket twice.
    final id = 'tavern_tickets_recipe_${ticket.number}_$index';
    return Semantics(
      identifier: id,
      child: RealmPressable.builder(
        key: ValueKey(id),
        onPressed: () => onOpenRecipe(line),
        builder: (context, states) => PressTint(
          states: states,
          corners: Leaf.small,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              spacing: 8,
              children: [
                Expanded(child: text),
                Icon(
                  RealmIcons.bookOpen,
                  color: colors.brand,
                  semanticLabel: strings.recipe,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
