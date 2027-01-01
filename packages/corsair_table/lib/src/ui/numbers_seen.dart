part of 'table_effects.dart';

/// What the table shows of a card in play that effects can change.
typedef CardNumbers = ({int power, int? cost, Set<CardKeyword> keywords});

/// A card that an effect has changed, as it was before, until what comes first
/// was seen: the card that was used, those that it shows, and those that it
/// plays.
class _OldNumbers(
  final String id,
  final CardNumbers numbers, {

  /// Whether the effect does this before it plays a card.
  required final bool isFirst,
}) {
  /// The widget after which, or with the start of which, the new ones are seen.
  Key? shownBy;

  /// The cards that differ between [before] and [after]. Energy is none of it:
  /// the player has seen the new power while giving it. What ends with a turn
  /// does so before the next one is seen.
  static List<_OldNumbers> between(
    ProjectedGameState before,
    ProjectedGameState after,
    CardCatalog catalog,
  ) {
    if (before.turnNumber != after.turnNumber) return const [];
    final isFirst = givesFirst(before, after, catalog);
    return [
      for (final seat in PlayerSeat.values)
        for (final card in cardInPlay(before.boardOf(seat)))
          if (after.findInPlay(card.instanceId) case (final owner, final now)
              when owner == seat && now.attachedEnergy == card.attachedEnergy)
            if (_numbersOf(before, seat, card, catalog) case final old
                when !_areSame(old, _numbersOf(after, seat, now, catalog)))
              _OldNumbers(card.instanceId, old, isFirst: isFirst),
    ];
  }

  static bool _areSame(CardNumbers a, CardNumbers b) =>
      a.power == b.power &&
      a.cost == b.cost &&
      setEquals(a.keywords, b.keywords);
}

CardNumbers _numbersOf(
  ProjectedGameState state,
  PlayerSeat seat,
  CardInstance card,
  CardCatalog catalog,
) => (
  power: state.effectivePower(seat, card, catalog),
  cost: catalog[card.cardId]?.cost == null
      ? null
      : state.effectiveCost(card, catalog),
  keywords: state.grantedKeywords(card, catalog),
);

/// The numbers that the table still shows for the card [id], if [now] are not
/// seen yet.
CardNumbers numbersSeen(BuildContext context, String id, CardNumbers now) =>
    context
        .dependOnInheritedWidgetOfExactType<_EffectScope>()
        ?.oldNumbers
        .where((old) => old.id == id)
        .firstOrNull
        ?.numbers ??
    now;

extension on _TableEffectsState {
  /// [show] is where the change of [id] is seen.
  void _showsNumbers(String id, Widget show) {
    for (final old in _oldNumbers) {
      if (old.id == id) old.shownBy ??= show.key;
    }
  }

  /// Changes the numbers that nothing else shows after [delay], or [afterPlays]
  /// if the effect plays cards before.
  void _holdNumbers(Duration delay, {required Duration afterPlays}) {
    for (final (isFirst, at) in [(true, delay), (false, afterPlays)]) {
      final left = [
        for (final old in _oldNumbers)
          if (old.shownBy == null && old.isFirst == isFirst) old,
      ];
      if (left.isEmpty || at == .zero) continue;
      final cue = _Cue(key: UniqueKey(), delay: at, onDone: _onDone);
      _running.add(cue);
      for (final old in left) {
        old.shownBy = cue.key;
      }
    }
    _keepOldNumbers(hasStarted: true);
  }

  /// Leaves out the numbers that were seen to change. Those of this step have
  /// nothing that shows them before it [hasStarted].
  void _keepOldNumbers({bool hasStarted = false}) {
    if (_oldNumbers.isEmpty) return;
    final shown = {for (final widget in _running) widget.key};
    final left = [
      for (final old in _oldNumbers)
        if (old.shownBy == null
            ? !hasStarted && _isAboutToShow
            : shown.contains(old.shownBy))
          old,
    ];
    if (left.length != _oldNumbers.length) _oldNumbers = left;
  }
}
