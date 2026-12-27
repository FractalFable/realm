import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_tile.dart';

/// Lets a player put the cards of [prompt] in order, and on the top or the
/// bottom of their pile.
class ArrangeCards extends StatefulWidget {
  /// Creates the controls for [prompt].
  const ArrangeCards({
    required this.prompt,
    required this.catalog,
    required this.onDone,
    super.key,
  });

  final ArrangeCardsPrompt prompt;
  final CardCatalog catalog;
  final ValueChanged<ArrangeCardsAction> onDone;

  @override
  State<ArrangeCards> createState() => _ArrangeCardsState();
}

class _ArrangeCardsState extends State<ArrangeCards> {
  late final List<CardInstance> _top = [...widget.prompt.cards];
  final List<CardInstance> _bottom = [];

  void _moveEarlier(List<CardInstance> cards, int index) =>
      setState(() => cards.insert(index - 1, cards.removeAt(index)));

  void _moveAcross(List<CardInstance> cards, int index) => setState(() {
    final card = cards.removeAt(index);
    (identical(cards, _top) ? _bottom : _top).add(card);
  });

  Widget _pile(String label, List<CardInstance> cards) {
    final isTop = identical(cards, _top);
    return Column(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Text(label, style: context.texts.label),
        Row(
          mainAxisSize: .min,
          spacing: 8,
          children: [
            for (final (index, card) in cards.indexed)
              Column(
                key: ValueKey('corsair_arrange_${card.instanceId}'),
                mainAxisSize: .min,
                children: [
                  BoardCardTile(
                    definition: widget.catalog.require(card.cardId),
                    words: widget.catalog.words,
                    instance: card,
                    compact: true,
                    width: 72,
                  ),
                  Row(
                    mainAxisSize: .min,
                    children: [
                      RealmIconButton(
                        key: ValueKey('corsair_earlier_${card.instanceId}'),
                        icon: const Icon(RealmIcons.arrowLeft),
                        tooltip: 'Move left',
                        onPressed: index == 0
                            ? null
                            : () => _moveEarlier(cards, index),
                      ),
                      if (widget.prompt.toBottom)
                        RealmIconButton(
                          key: ValueKey('corsair_across_${card.instanceId}'),
                          icon: Icon(
                            isTop ? RealmIcons.arrowDown : RealmIcons.arrowUp,
                          ),
                          tooltip: isTop
                              ? 'Move to the bottom'
                              : 'Move to the top',
                          onPressed: () => _moveAcross(cards, index),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  // The button is beside the cards, so that it stays in sight on a low screen.
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: .center,
    spacing: 12,
    children: [
      Flexible(
        child: SingleChildScrollView(
          scrollDirection: .horizontal,
          child: Row(
            mainAxisSize: .min,
            crossAxisAlignment: .start,
            spacing: 24,
            children: [
              if (_top.isNotEmpty) _pile('Top', _top),
              if (_bottom.isNotEmpty) _pile('Bottom', _bottom),
            ],
          ),
        ),
      ),
      RealmButton(
        key: const ValueKey('corsair_arrange_done'),
        onPressed: () => widget.onDone(
          ArrangeCardsAction(
            top: [for (final card in _top) card.instanceId],
            bottom: [for (final card in _bottom) card.instanceId],
          ),
        ),
        child: const Text('Done'),
      ),
    ],
  );
}
