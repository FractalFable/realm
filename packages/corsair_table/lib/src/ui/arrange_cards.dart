import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import 'card_picker.dart';
import 'card_preview.dart';
import 'card_tile.dart';
import 'pile_places.dart';

/// Lets a player say whether the cards of [prompt] all go to the top or all to
/// the bottom of their pile, and then put them in order: by dragging a card to
/// its place, or by tapping the card and then the place. A single card has no
/// order, so one button says where it goes.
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

  /// Whether the player says to which end the cards go. If [prompt] has the
  /// whole pile of [pileSize] cards, the top and the bottom are only an order.
  static bool splits(ArrangeCardsPrompt prompt, {required int pileSize}) =>
      prompt.toBottom && pileSize > prompt.cards.length;

  @override
  State<ArrangeCards> createState() => _ArrangeCardsState();
}

class _ArrangeCardsState extends State<ArrangeCards> {
  late final List<CardInstance> _cards = [...widget.prompt.cards];
  String? _chosen;

  /// The end to which all cards go, or `null` until the player has said it.
  bool? _toBottom;

  bool get _splits =>
      ArrangeCards.splits(widget.prompt, pileSize: widget.pileSize);

  /// Whether the cards lie below all others of the pile.
  bool get _isBelow => widget.prompt.atBottom || (_toBottom ?? false);

  /// Moves [id] to where [before] is.
  void _move(String id, CardInstance before) => setState(() {
    _chosen = null;
    if (id == before.instanceId) return;
    final to = _cards.indexOf(before);
    final card = _cards.removeAt(_cards.indexWhere((c) => c.instanceId == id));
    // To the right, it takes the place that it is put on.
    _cards.insert(to, card);
  });

  Widget _place(CardInstance card, {required Widget child}) =>
      DragTarget<String>(
        onAcceptWithDetails: (d) => _move(d.data, card),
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

  Widget _card(CardInstance card, double width) {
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
        final chosen => _move(chosen, card),
      },
    );
    return _place(
      card,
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

  /// What stands above the card at [index].
  String _captionOf(int index) {
    final prompt = widget.prompt;
    if (prompt.firstToDeck) {
      return index == 0
          ? 'Top of deck'
          : '${pilePlace(index - 1, size: _cards.length - 1)} '
                '${widget.catalog.words.life}';
    }
    if (_splits && _toBottom == null) return '';
    return pilePlace(
      index + (_isBelow ? widget.pileSize - _cards.length : 0),
      size: widget.pileSize,
      fromBottom: _isBelow,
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
    return '${_isBelow
            ? 'Bottom of '
            : _toBottom == false
            ? 'Top of '
            : ''}'
        '${prompt.owner == prompt.player ? 'Your' : "Opponent's"} $pile';
  }

  /// What the order means for the match.
  String get _rule {
    final prompt = widget.prompt;
    if (prompt.life) return 'The top card is taken first';
    return _isBelow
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
    final isAsked = _splits && _toBottom == null;
    return CardPanel(
      title: _title,
      note: _chosen != null
          ? 'Now tap its new place'
          : isAsked
          ? 'All of them go to the same end. You choose their order next'
          : prompt.firstToDeck
          ? 'The first card goes on top of the deck'
          : '$_rule. Drag a card to its new place, or tap both',
      actions: [
        if (isAsked) ...[
          _button('top', 'All on Top', () => _choose(toBottom: false)),
          _button('bottom', 'All at the Bottom', () => _choose(toBottom: true)),
        ] else ...[
          if (_toBottom case final toBottom?)
            _button(
              'other_end',
              toBottom ? 'Top Instead' : 'Bottom Instead',
              () => _choose(toBottom: !toBottom),
            ),
          _button(
            'done',
            'Done',
            () => _toBottom ?? false
                ? _finish(top: const [], bottom: _cards)
                : _finish(top: _cards),
          ),
        ],
      ],
      child: LayoutBuilder(
        builder: (context, box) {
          final width = cardWidthFor(
            _cards.length,
            box.biggest,
            least: 64,
            above: MediaQuery.textScalerOf(context)
                .scale(ArrangeCards.captionHeight),
          );
          return Center(
            child: SingleChildScrollView(
              child: Wrap(
                alignment: .center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (i, card) in _cards.indexed)
                    _captioned(_captionOf(i), width, _card(card, width)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _choose({required bool toBottom}) => setState(() {
    _toBottom = toBottom;
    _chosen = null;
  });
}
