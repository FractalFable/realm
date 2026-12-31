import 'package:corsair_core/corsair_core.dart';
import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

/// Which cards of a deck stay bright while people look at one of its numbers.
@immutable
sealed class const DeckHighlight() {
  /// Whether [card] is one of them. It is `null` if the catalog lacks it.
  bool holds(CardDefinition? card);
}

/// The cards behind one bar of the cost curve.
class const CostHighlight(final int bucket) extends DeckHighlight {
  /// Costs from here on share a bar.
  static const int last = 7;

  // As in the cost curve, which counts a card without a cost as 0.
  @override
  bool holds(CardDefinition? card) =>
      (card?.cost ?? 0).clamp(0, last) == bucket;

  @override
  bool operator ==(Object other) =>
      other is CostHighlight && other.bucket == bucket;

  @override
  int get hashCode => Object.hash(CostHighlight, bucket);
}

/// The cards with one counter, or with none if [counter] is 0.
class const CounterHighlight(final int counter) extends DeckHighlight {
  @override
  bool holds(CardDefinition? card) => card?.counter == counter;

  @override
  bool operator ==(Object other) =>
      other is CounterHighlight && other.counter == counter;

  @override
  int get hashCode => Object.hash(CounterHighlight, counter);
}

/// Lets each [HighlightSource] in [child] dim the [HighlightedCard]s in it that
/// it is not about.
///
/// The mouse does that while it is on a number. A tap or a click keeps it, so
/// that it also works on a phone and while the deck scrolls. Another one ends
/// it.
class const DeckHighlighter({
  /// The cards of the deck, without its Leader. A number that none of them has
  /// dims nothing.
  required final Iterable<CardDefinition?> cards,

  /// Which deck it is. For another one, nothing is kept.
  required final Object? deck,
  required final Widget child,
  super.key,
}) extends StatefulWidget {
  @override
  State<DeckHighlighter> createState() => _DeckHighlighterState();
}

class _DeckHighlighterState extends State<DeckHighlighter> {
  DeckHighlight? _pointedAt;
  DeckHighlight? _kept;

  bool _isInDeck(DeckHighlight? highlight) =>
      highlight != null && widget.cards.any(highlight.holds);

  @override
  void didUpdateWidget(DeckHighlighter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.deck != oldWidget.deck || !_isInDeck(_kept)) {
      _kept = null;
    }
  }

  void _enter(DeckHighlight highlight) =>
      setState(() => _pointedAt = highlight);

  void _leave(DeckHighlight highlight) {
    // The mouse may be on the next one already.
    if (_pointedAt == highlight) {
      setState(() => _pointedAt = null);
    }
  }

  void _toggle(DeckHighlight highlight) {
    if (_isInDeck(highlight)) {
      setState(() => _kept = _kept == highlight ? null : highlight);
    }
  }

  @override
  Widget build(BuildContext context) => _HighlightScope(
    state: this,
    shown: _isInDeck(_pointedAt) ? _pointedAt : _kept,
    kept: _kept,
    child: widget.child,
  );
}

class const _HighlightScope({
  required final _DeckHighlighterState state,
  required final DeckHighlight? shown,
  required final DeckHighlight? kept,
  required super.child,
}) extends InheritedWidget {
  static _HighlightScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType();

  @override
  bool updateShouldNotify(_HighlightScope oldWidget) =>
      shown != oldWidget.shown || kept != oldWidget.kept;
}

/// A number of a deck that shows its cards. Without a [DeckHighlighter] around
/// it, it is only its [child].
///
/// Screen readers do not hear of it, because it changes only how cards look.
class const HighlightSource({
  required final DeckHighlight highlight,
  required final Widget child,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scope = _HighlightScope.maybeOf(context);
    if (scope == null) {
      return child;
    }
    final colors = context.colors;
    final isShown = scope.shown == highlight;
    return MouseRegion(
      onEnter: (_) => scope.state._enter(highlight),
      onExit: (_) => scope.state._leave(highlight),
      child: GestureDetector(
        behavior: .opaque,
        excludeFromSemantics: true,
        onTap: () => scope.state._toggle(highlight),
        child: DecoratedBox(
          position: .foreground,
          decoration: BoxDecoration(
            color: colors.ink.withValues(alpha: isShown ? 0.1 : 0),
            borderRadius: .circular(4),
            border: scope.kept == highlight
                ? Border.all(color: colors.brand, width: 2)
                : null,
          ),
          child: child,
        ),
      ),
    );
  }
}

/// A card of a deck, dim while a [HighlightSource] shows others.
class const HighlightedCard({
  /// The card, or `null` if the catalog lacks it.
  required final CardDefinition? card,
  required final Widget child,

  /// Whether this is the Leader, which no number of the deck counts.
  final bool isLeader = false,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final shown = _HighlightScope.maybeOf(context)?.shown;
    final isBright = shown == null || (!isLeader && shown.holds(card));
    return AnimatedOpacity(
      opacity: isBright ? 1 : 0.25,
      duration: MediaQuery.disableAnimationsOf(context)
          ? .zero
          : const Duration(milliseconds: 120),
      child: child,
    );
  }
}
