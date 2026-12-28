import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_picker.dart';
import 'card_preview.dart';
import 'card_tile.dart';

/// Lets a player put the cards of [prompt] in order, and on the top or the
/// bottom of their pile: by dragging a card to its place, or by tapping the
/// card and then the place.
class const ArrangeCards({
  required final ArrangeCardsPrompt prompt,
  required final CardCatalog catalog,
  required final ValueChanged<ArrangeCardsAction> onDone,
  super.key,
}) extends StatefulWidget {
  @override
  State<ArrangeCards> createState() => _ArrangeCardsState();
}

class _ArrangeCardsState extends State<ArrangeCards> {
  late final List<CardInstance> _top = [...widget.prompt.cards];
  final List<CardInstance> _bottom = [];
  String? _chosen;

  /// Moves [id] to where [before] is in [pile], or to the end.
  void _move(String id, List<CardInstance> pile, {CardInstance? before}) =>
      setState(() {
        _chosen = null;
        if (id == before?.instanceId) return;
        final from = _top.any((c) => c.instanceId == id) ? _top : _bottom;
        final index = from.indexWhere((c) => c.instanceId == id);
        var to = before == null ? pile.length : pile.indexOf(before);
        final card = from.removeAt(index);
        // To the right in the same pile, it takes the place that it is put on.
        if (before == null && identical(from, pile)) to--;
        pile.insert(to, card);
      });

  Widget _place(
    List<CardInstance> pile, {
    required Widget child,
    CardInstance? card,
  }) => DragTarget<String>(
    onAcceptWithDetails: (d) => _move(d.data, pile, before: card),
    builder: (context, dragged, _) => dragged.isEmpty
        ? child
        : DecoratedBox(
            position: .foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: context.colors.brand, width: 4),
            ),
            child: child,
          ),
  );

  Widget _card(List<CardInstance> pile, CardInstance card, double width) {
    final id = card.instanceId;
    final definition = widget.catalog.require(card.cardId);
    final words = widget.catalog.words;
    Widget tile({bool isKeyed = false}) => BoardCardTile(
      key: isKeyed ? ValueKey('corsair_arrange_$id') : null,
      definition: definition,
      words: words,
      instance: card,
      width: width,
      selected: _chosen == id,
      onTap: () => switch (_chosen) {
        null => setState(() => _chosen = id),
        final chosen => _move(chosen, pile, before: card),
      },
    );
    return _place(
      pile,
      card: card,
      child: Draggable<String>(
        data: id,
        feedback: Opacity(opacity: 0.85, child: tile()),
        childWhenDragging: Opacity(opacity: 0.35, child: tile()),
        child: PreviewOnHover(
          card: PreviewedCard(definition: definition, words: words),
          child: tile(isKeyed: true),
        ),
      ),
    );
  }

  Widget _pile(String label, List<CardInstance> pile, double width) {
    final colors = context.colors;
    final name = identical(pile, _top) ? 'top' : 'bottom';
    return Column(
      mainAxisSize: .min,
      spacing: 4,
      children: [
        Text(label, style: context.texts.small),
        Wrap(
          alignment: .center,
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final card in pile) _card(pile, card, width),
            // The end of the pile, while there is somewhere to go from.
            if (widget.prompt.toBottom)
              _place(
                pile,
                child: RealmPressable(
                  key: ValueKey('corsair_arrange_end_$name'),
                  corners: BorderRadius.circular(10),
                  onPressed: _chosen == null
                      ? null
                      : () => _move(_chosen!, pile),
                  child: Semantics(
                    label: 'End of $label',
                    child: Container(
                      width: width,
                      height: BoardCardTile.heightFor(width),
                      decoration: BoxDecoration(
                        color: colors.sunken,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _chosen == null ? colors.line : colors.ember,
                          width: _chosen == null ? 1 : 3,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    final words = widget.catalog.words;
    final pile = prompt.life ? words.life : 'Deck';
    return CardPanel(
      title:
          '${prompt.atBottom ? 'Bottom of ' : ''}'
          '${prompt.owner == prompt.player ? 'Your' : "Opponent's"} $pile',
      note: prompt.firstToDeck
          ? 'The first card goes on top of the deck'
          : 'Move the cards into order',
      actions: [
        Semantics(
          identifier: 'corsair_arrange_done',
          child: RealmButton(
            key: const ValueKey('corsair_arrange_done'),
            onPressed: () => widget.onDone(
              ArrangeCardsAction(
                top: [for (final card in _top) card.instanceId],
                bottom: [for (final card in _bottom) card.instanceId],
              ),
            ),
            child: const Text('Done'),
          ),
        ),
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final piles = prompt.toBottom ? 2 : 1;
          final label = MediaQuery.textScalerOf(context).scale(24);
          final width = cardWidthFor(
            prompt.cards.length + (prompt.toBottom ? 1 : 0),
            Size(
              box.maxWidth,
              (box.maxHeight - (piles - 1) * 12) / piles - label,
            ),
            least: 64,
          );
          return Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: .min,
                spacing: 12,
                children: [
                  _pile(
                    switch (prompt) {
                      ArrangeCardsPrompt(firstToDeck: true) =>
                        'First to the deck, then ${words.life} from the top',
                      ArrangeCardsPrompt(atBottom: true) => 'Very bottom last',
                      _ => 'Top first',
                    },
                    _top,
                    width,
                  ),
                  if (prompt.toBottom) _pile('Bottom', _bottom, width),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
