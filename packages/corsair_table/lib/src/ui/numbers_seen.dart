part of 'table_effects.dart';

/// What the table shows of a card in play that effects can change.
typedef CardNumbers = ({int power, int? cost, Set<CardKeyword> keywords});

/// A card that an effect has changed, as it was before, until what comes first
/// was seen: the card that was used, those that it shows, and those that it
/// plays.
class _OldNumbers(
  final String id,
  final CardNumbers numbers, {

  /// The played cards that are seen before the change, or null for all.
  required final Set<String>? waitsFor,
}) {
  /// The widget after which, or with the start of which, the new ones are seen.
  Key? shownBy;

  /// The cards that differ between [before] and [after], but not those that got
  /// Energy by hand: the player has seen the new power while giving it. What
  /// ends with a turn does so before the next one is seen.
  static List<_OldNumbers> between(
    ProjectedGameState before,
    ProjectedGameState after,
    CardCatalog catalog,
  ) {
    if (before.turnNumber != after.turnNumber) return const [];
    final waitsFor = givesFirst(before, after, catalog)
        ? playedFirst(before, after)
        : null;
    return [
      for (final seat in PlayerSeat.values)
        for (final card in cardInPlay(before.boardOf(seat)))
          if (after.findInPlay(card.instanceId) case (final owner, final now)
              when owner == seat &&
                  !gotEnergyByHand(before, after, now.instanceId))
            if (_numbersOf(before, seat, card, catalog) case final old
                when !_areSame(old, _numbersOf(after, seat, now, catalog)))
              _OldNumbers(card.instanceId, old, waitsFor: waitsFor),
    ];
  }

  /// Whether the match has gone on so far that nobody waits for this change.
  bool isOver(ProjectedGameState before, ProjectedGameState after) =>
      before.turnNumber != after.turnNumber ||
      gotEnergyByHand(before, after, id);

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
  CardNumbers? _oldOf(String id) =>
      _oldNumbers.where((old) => old.id == id).firstOrNull?.numbers;

  /// [show] is where the change of [id] is seen.
  void _showsNumbers(String id, Widget show) {
    for (final old in _oldNumbers) {
      if (old.id == id) old.shownBy ??= show.key;
    }
  }

  /// Changes the numbers that nothing else shows at the time that [timeOf] says
  /// for the played cards before it.
  void _holdNumbers(Duration Function(Set<String>? cards) timeOf) {
    for (final old in _oldNumbers) {
      if (old.shownBy != null) continue;
      final delay = timeOf(old.waitsFor);
      if (delay == .zero) continue;
      final cue = _Cue(key: UniqueKey(), delay: delay, onDone: _onDone);
      _running.add(cue);
      old.shownBy = cue.key;
    }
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
