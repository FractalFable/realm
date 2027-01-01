import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_picker.dart';
import 'card_preview.dart';
import 'card_tile.dart';
import 'pile_places.dart';

/// Lets a player put the cards of [prompt] in order, and on the top or the
/// bottom of their pile: by dragging a card to its place, or by tapping the
/// card and then the place. A single card has no order, so one button says
/// where it goes.
class const ArrangeCards({
  required final ArrangeCardsPrompt prompt,
  required final CardCatalog catalog,

  /// How many cards the pile has, with those of [prompt].
  required final int pileSize,
  required final ValueChanged<ArrangeCardsAction> onDone,
  super.key,
}) extends StatefulWidget {
  /// How high the words above each card are, before the text is scaled.
  static const captionHeight = 26.0;

  /// Whether the player says which cards go to the bottom. If [prompt] has the
  /// whole pile of [pileSize] cards, the top and the bottom are only an order.
  static bool splits(ArrangeCardsPrompt prompt, {required int pileSize}) =>
      prompt.toBottom && pileSize > prompt.cards.length;

  @override
  State<ArrangeCards> createState() => _ArrangeCardsState();
}

class _ArrangeCardsState extends State<ArrangeCards> {
  late final List<CardInstance> _top = [...widget.prompt.cards];
  final List<CardInstance> _bottom = [];
  String? _chosen;

  bool get _splits =>
      ArrangeCards.splits(widget.prompt, pileSize: widget.pileSize);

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

  /// What stands above the card at [index] of [pile].
  String _captionOf(List<CardInstance> pile, int index) {
    final prompt = widget.prompt;
    if (prompt.firstToDeck) {
      return index == 0
          ? 'Top of deck'
          : '${pilePlace(index - 1, size: pile.length - 1)} '
                '${widget.catalog.words.life}';
    }
    final isBelow = prompt.atBottom || identical(pile, _bottom);
    return pilePlace(
      index + (isBelow ? widget.pileSize - pile.length : 0),
      size: widget.pileSize,
      fromBottom: isBelow,
    );
  }

  /// [child] with [caption] above it. Each has the same height.
  Widget _captioned(String caption, double width, Widget child) => Column(
    mainAxisSize: .min,
    children: [
      SizedBox(
        width: width,
        height: MediaQuery.textScalerOf(context)
            .scale(ArrangeCards.captionHeight),
        child: FittedBox(
          fit: .scaleDown,
          child: caption.isEmpty ? null : PilePlaceLabel(caption),
        ),
      ),
      child,
    ],
  );

  /// The place behind the last card of [pile].
  Widget _end(List<CardInstance> pile, double width) {
    final colors = context.colors;
    final isTop = identical(pile, _top);
    final chosen = _chosen;
    return _place(
      pile,
      child: RealmPressable(
        key: ValueKey('corsair_arrange_end_${isTop ? 'top' : 'bottom'}'),
        corners: BorderRadius.circular(10),
        onPressed: chosen == null ? null : () => _move(chosen, pile),
        child: Container(
          width: width,
          height: BoardCardTile.heightFor(width),
          padding: const .all(6),
          decoration: BoxDecoration(
            color: colors.sunken,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: chosen == null ? colors.line : colors.ember,
              width: chosen == null ? 1 : 3,
            ),
          ),
          child: FittedBox(
            fit: .scaleDown,
            child: Text(
              isTop ? 'To the\nTop' : 'To the\nBottom',
              textAlign: .center,
              style: context.texts.small,
            ),
          ),
        ),
      ),
    );
  }

  Widget _pile(List<CardInstance> pile, double width) => Wrap(
    alignment: .center,
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (i, card) in pile.indexed)
        _captioned(_captionOf(pile, i), width, _card(pile, card, width)),
      // Within a pile, a card takes the place of another one. So its end is
      // only for cards of the other pile.
      if (_splits && (identical(pile, _top) ? _bottom : _top).isNotEmpty)
        _captioned('', width, _end(pile, width)),
    ],
  );

  void _finish({
    required List<CardInstance> top,
    List<CardInstance> bottom = const [],
  }) => widget.onDone(
    ArrangeCardsAction(
      top: [for (final card in top) card.instanceId],
      bottom: [for (final card in bottom) card.instanceId],
    ),
  );

  Widget _button(String name, String label, VoidCallback onPressed) =>
      Semantics(
        identifier: 'corsair_arrange_$name',
        child: InkButton(
          key: ValueKey('corsair_arrange_$name'),
          onPressed: onPressed,
          child: Text(label),
        ),
      );

  String get _title {
    final prompt = widget.prompt;
    final pile = prompt.life ? widget.catalog.words.life : 'Deck';
    return '${prompt.atBottom ? 'Bottom of ' : ''}'
        '${prompt.owner == prompt.player ? 'Your' : "Opponent's"} $pile';
  }

  /// What the order means for the match.
  String get _rule {
    final prompt = widget.prompt;
    if (prompt.life) return 'The top card is taken first';
    return prompt.atBottom
        ? 'The bottom card is drawn last'
        : 'The top card is drawn first';
  }

  /// One card, large, and a button for each place where it can go.
  Widget _single(CardInstance card) {
    final prompt = widget.prompt;
    final definition = widget.catalog.require(card.cardId);
    final words = widget.catalog.words;
    return CardPanel(
      title: _title,
      note: prompt.firstToDeck
          ? 'The only card. It goes on top of the deck'
          : widget.pileSize == 1
          ? 'The only card, so it stays where it is'
          : _splits
          ? 'The top card of ${widget.pileSize}'
          : 'The top card of ${widget.pileSize}. It stays there',
      actions: _splits
          ? [
              _button('top', 'Keep on Top', () => _finish(top: [card])),
              _button(
                'bottom',
                'Move to Bottom',
                () => _finish(top: const [], bottom: [card]),
              ),
            ]
          : [
              _button('done', 'OK', () => _finish(top: [card])),
            ],
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: SingleChildScrollView(
            child: PreviewOnHover(
              card: PreviewedCard(definition: definition, words: words),
              child: BoardCardTile(
                key: ValueKey('corsair_arrange_${card.instanceId}'),
                definition: definition,
                words: words,
                instance: card,
                width: cardWidthFor(1, box.biggest, least: 64),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.prompt;
    if (prompt.cards case [final card]) return _single(card);
    final splits = _splits;
    return CardPanel(
      title: _title,
      note: _chosen != null
          ? 'Now tap its new place'
          : prompt.firstToDeck
          ? 'The first card goes on top of the deck'
          : '$_rule. Drag a card to its new place, or tap both',
      actions: [
        _button('done', 'Done', () => _finish(top: _top, bottom: _bottom)),
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final piles = splits ? 2 : 1;
          final width = cardWidthFor(
            prompt.cards.length + (splits ? 1 : 0),
            Size(box.maxWidth, (box.maxHeight - (piles - 1) * 12) / piles),
            least: 64,
            above: MediaQuery.textScalerOf(context)
                .scale(ArrangeCards.captionHeight),
          );
          return Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: .min,
                spacing: 12,
                children: [
                  _pile(_top, width),
                  if (splits) _pile(_bottom, width),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
