import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'voyage_parts.dart';
import 'voyage_texts.dart';

/// Introduces an opponent before a fight.
class VoyageFightView extends StatelessWidget {
  /// Creates a [VoyageFightView].
  const VoyageFightView({
    required this.fight,
    required this.run,
    required this.isOpen,
    required this.cardBuilder,
    required this.onFight,
    super.key,
  });

  /// What is about to happen.
  final VoyageFight fight;

  /// The voyage so far.
  final VoyageRun run;

  /// Whether the player has left this fight in the middle.
  final bool isOpen;

  /// Draws the Leader of the opponent.
  final VoyageCardBuilder cardBuilder;

  /// Opens the table.
  final void Function(VoyageFight fight) onFight;

  @override
  Widget build(BuildContext context) {
    final leader = fight.catalog.require(fight.opponentDeck.leaderId);
    final lost = switch (run.stop) {
      BeforeFight(:final lost) => lost,
      _ => 0,
    };
    final words = Column(
      crossAxisAlignment: .start,
      spacing: 12,
      children: [
        RealmTag(
          tone: switch (fight.opponent.kind) {
            .fight => .calm,
            .elite => .attention,
            .boss => .bad,
          },
          child: Text(switch (fight.opponent.kind) {
            .fight => 'Fight',
            .elite => 'Elite fight',
            .boss => 'Boss of sea ${run.sea}',
          }),
        ),
        Semantics(
          header: true,
          child: Text(fight.opponent.name, style: context.texts.title),
        ),
        if (fight.opponent.text case final text?) Text(text),
        for (final strength in strengthsOf(fight))
          Text('• $strength', style: context.texts.small),
        for (final treasure in fight.opponentTreasures)
          TreasureTile(treasure: treasure),
        Text(
          'In sea ${run.sea}, you can have up to ${fight.energyLimit} '
          '${fight.catalog.words.energy}, and get '
          '${fight.catalog.rules.energyEachTurn} in each turn after the first.',
          key: const ValueKey('corsair_voyage_energy'),
          style: context.texts.small,
        ),
        if (lost > 0)
          RealmTag(
            tone: .bad,
            icon: const Icon(RealmIcons.heartBreak),
            child: Text('You have lost to them ${counted(lost, 'time')}'),
          ),
        Text(
          run.lives == 1
              ? 'This is your last life. If you lose, the voyage is over.'
              : 'If you lose, it costs a life and you fight again.',
          style: context.texts.small,
        ),
        VoyageButton(
          name: 'corsair_voyage_fight',
          label: isOpen ? 'Continue Fight' : 'Fight',
          icon: RealmIcons.sword,
          kind: RealmButton.new,
          onPressed: () => onFight(fight),
        ),
      ],
    );
    return RealmCard(
      padding: const .all(16),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 560;
          final card = SizedBox(
            // Larger where the words above it leave the height for it.
            width: isNarrow && MediaQuery.sizeOf(context).height < 1000
                ? 240
                : 300,
            child: SelectionContainer.disabled(child: cardBuilder(leader)),
          );
          return isNarrow
              ? Column(
                  crossAxisAlignment: .stretch,
                  spacing: 16,
                  // The button first: a card with much text is tall.
                  children: [
                    words,
                    Center(child: card),
                  ],
                )
              : Row(
                  crossAxisAlignment: .start,
                  spacing: 20,
                  children: [
                    card,
                    Expanded(child: words),
                  ],
                );
        },
      ),
    );
  }
}
