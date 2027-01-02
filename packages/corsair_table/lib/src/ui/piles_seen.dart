part of 'table_effects.dart';

/// A card that leaves a pile or comes to one, until that was seen. The match has
/// it where it goes already, but the table shows it where it was.
class _PileCard({
  /// The deck, the trash, the Life, or the hidden hand that it is about.
  required final TablePlace pile,
  required final bool isLeaving,

  /// What happens to it.
  required final TableEffect effect,

  /// The card, if it can be seen.
  final CardInstance? card,
}) {
  /// The widget that shows [effect], once there is one.
  Key? shownBy;

  /// Where a card that leaves was, counted from the start of its pile.
  int index = 0;

  /// The place in the Life that it leaves.
  ProjectedLifeSlot? slot;
}

/// What the table shows of the piles of a player.
typedef PilesSeen = ({
  List<CardInstance> trash,
  List<ProjectedLifeSlot> life,
  int deck,
  int hand,
});

/// The piles of [board] as the table shows them: a card that is still on its way,
/// or large in the middle, is not in the pile to which it goes.
PilesSeen pilesSeen(BuildContext context, ProjectedPlayerBoard board) =>
    _pilesOf(
      board,
      context.dependOnInheritedWidgetOfExactType<_EffectScope>()?.onTheirWay ??
          const [],
    );

PilesSeen _pilesOf(ProjectedPlayerBoard board, List<_PileCard> cards) {
  final seat = board.seat;
  Iterable<_PileCard> of(TablePlace pile, {required bool isLeaving}) =>
      cards.where((card) => card.pile == pile && card.isLeaving == isLeaving);
  int count(TablePlace pile, int now) => math.max(
    0,
    now + of(pile, isLeaving: true).length - of(pile, isLeaving: false).length,
  );

  final coming = {
    for (final card in of(.trash(seat), isLeaving: false))
      card.card?.instanceId,
  };
  final trash = [
    for (final card in board.trash)
      if (!coming.contains(card.instanceId)) card,
  ];
  for (final _PileCard(:card, :index) in of(.trash(seat), isLeaving: true)) {
    if (card == null ||
        coming.contains(card.instanceId) ||
        trash.any((other) => other.instanceId == card.instanceId)) {
      continue;
    }
    trash.insert(math.min(index, trash.length), card);
  }

  final life = [...board.life];
  for (final _PileCard(:card) in of(.life(seat), isLeaving: false)) {
    if (life.isEmpty) break;
    final own = life.indexWhere((slot) => slot.instanceId == card?.instanceId);
    // One that lies face down looks like any other.
    life.removeAt(
      own >= 0 ? own : math.max(0, life.indexWhere((slot) => !slot.faceUp)),
    );
  }
  for (final _PileCard(:slot, :index) in of(.life(seat), isLeaving: true)) {
    if (slot != null) life.insert(math.min(index, life.length), slot);
  }
  return (
    trash: trash,
    life: life,
    deck: count(.deck(seat), board.deckCount),
    hand: count(.hand(seat), board.handCount),
  );
}

/// The cards that [effects] take from a pile or bring to one between [before]
/// and [after]. At first, the piles look as they were in [before].
List<_PileCard> _pileCardsBetween(
  ProjectedGameState before,
  ProjectedGameState after,
  List<TableEffect> effects,
) {
  final cards = <_PileCard>[];
  void move(
    TableEffect effect, {
    TablePlace? from,
    TablePlace? to,
    CardInstance? card,
  }) {
    for (final (pile, isLeaving) in [(from, true), (to, false)]) {
      if (pile == null || pile.isCard) continue;
      cards.add(
        _PileCard(pile: pile, isLeaving: isLeaving, card: card, effect: effect),
      );
    }
  }

  // A used trigger takes its card out of the Life, wherever that goes then.
  final triggers = <String>{};
  for (final effect in effects.whereType<CardsRevealed>()) {
    final CardsRevealed(:cards) = effect;
    final seat = cards.seat;
    CardInstance? inTrash(String? id) => after
        .boardOf(seat)
        .trash
        .where((card) => card.instanceId == id)
        .firstOrNull;
    switch (cards.reason) {
      case .shown:
        break;
      case .taken:
        for (final _ in cards.cardIds) {
          move(effect, from: .deck(seat), to: .hand(seat));
        }
      case .trashed || .trashedAtRandom:
        for (final id in cards.trashedIds) {
          final card = inTrash(id);
          move(
            effect,
            from: cards.reason == .trashed ? .deck(seat) : .hand(seat),
            to: card == null ? null : .trash(seat),
            card: card,
          );
        }
      case .trigger:
        final id = cards.lifeCardId;
        if (id == null) continue;
        triggers.add(id);
        final card = inTrash(id);
        move(
          effect,
          from: .life(seat),
          to: card == null ? null : .trash(seat),
          card: card,
        );
    }
  }
  for (final effect in effects.whereType<CardMoved>()) {
    final CardMoved(:seat, :from, :to, :card) = effect;
    move(
      effect,
      from: from == TablePlace.life(seat) && triggers.contains(card?.instanceId)
          ? null
          : from,
      to: to,
      card: card,
    );
  }

  for (final seat in PlayerSeat.values) {
    final was = before.boardOf(seat);
    final now = after.boardOf(seat);
    for (final (TablePlace pile, int gained) in [
      (TablePlace.trash(seat), now.trash.length - was.trash.length),
      (TablePlace.life(seat), now.life.length - was.life.length),
      (TablePlace.deck(seat), now.deckCount - was.deckCount),
      (TablePlace.hand(seat), now.handCount - was.handCount),
    ]) {
      // Some of it had left before this, such as a Life card whose owner was
      // asked about its trigger, or is made up for by what nobody sees.
      int excess() => cards
          .where((card) => card.pile == pile)
          .fold(-gained, (sum, card) => sum + (card.isLeaving ? -1 : 1));
      while (excess() != 0) {
        final last = cards.lastIndexWhere(
          (card) => card.pile == pile && card.isLeaving == excess() < 0,
        );
        if (last < 0) break;
        cards.removeAt(last);
      }
    }

    final closed = [
      for (final (index, slot) in was.life.indexed)
        if (!slot.faceUp ||
            !now.life.any((other) => other.instanceId == slot.instanceId))
          (index, slot),
    ];
    for (final card in cards.where((card) => card.isLeaving)) {
      final id = card.card?.instanceId;
      if (card.pile == TablePlace.trash(seat)) {
        card.index = math.max(
          0,
          was.trash.indexWhere((other) => other.instanceId == id),
        );
      } else if (card.pile == TablePlace.life(seat) && closed.isNotEmpty) {
        final own = closed.indexWhere((place) => place.$2.instanceId == id);
        final (index, slot) = closed.removeAt(math.max(0, own));
        card
          ..index = index
          ..slot = slot;
      }
    }
  }
  return cards;
}

extension on _TableEffectsState {
  /// [by] shows [effect] from now on.
  void _showsPileCards(TableEffect effect, Widget by) {
    for (final card in _onTheirWay) {
      if (identical(card.effect, effect)) card.shownBy = by.key;
    }
  }

  /// [shownBy] has started: the cards that it shows have left their piles, and
  /// have their new numbers.
  void _hasBegun(Key shownBy) {
    if (!mounted ||
        !_onTheirWay.any((card) => card.isLeaving && card.shownBy == shownBy) &&
            !_oldNumbers.any((old) => old.shownBy == shownBy)) {
      return;
    }
    // It has started and may be over.
    // ignore: invalid_use_of_protected_member
    setState(() {
      _onTheirWay = [
        for (final card in _onTheirWay)
          if (!card.isLeaving || card.shownBy != shownBy) card,
      ];
      _oldNumbers = [
        for (final old in _oldNumbers)
          if (old.shownBy != shownBy) old,
      ];
    });
  }

  /// Leaves out the cards that nothing shows any more: they are where they go.
  void _keepPileCards() {
    if (_onTheirWay.isEmpty) return;
    final shown = {
      for (final widget in _running) widget.key,
      for (final widget in _nextReveals) widget.key,
    };
    final left = [
      for (final card in _onTheirWay)
        if (card.shownBy == null || shown.contains(card.shownBy)) card,
    ];
    if (left.length != _onTheirWay.length) _onTheirWay = left;
  }
}
