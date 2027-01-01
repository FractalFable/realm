part of 'game_table_screen.dart';

/// What the player does with cards: playing them from the hand, attacking, and
/// answering a question with those on the table.
mixin _CardMoves on _EnergyHolding, _TapChoices {
  final List<String> _pendingMultiTargets = [];

  /// The card for which the player is choosing how much Energy it gets.
  String? _givingTo;

  /// Ends what the player has begun with another card.
  void _startDrag() {
    _roomFor = null;
    context.read<TableCubit>().clearSelection();
  }

  /// The player lets go of the card [id] of the hand.
  void _dropHandCard(String id) {
    if (_drag.isOverTable && _play(id, spot: _drag.spot)) {
      _drag.drop();
    } else {
      _drag.goBack();
    }
  }

  /// The player lets go of the arrow from the card [id].
  void _dropAttack(String id) {
    final target = _drag.aimedAt;
    if (target == null) return _drag.goBack();
    _drag.drop();
    unawaited(
      context.read<TableCubit>().submitAction(
        DeclareAttackAction(attackerInstanceId: id, targetInstanceId: target),
      ),
    );
  }

  /// Whether there is something to choose for the card [id].
  bool _canGive(String id) =>
      widget.active.bottomBoard.activeEnergy > 1 &&
      hintsOf(widget.active, widget.catalog).energyTargetIds.contains(id);

  /// Plays [card] of the hand. On a full board, the player first taps the
  /// Character that makes room. Where the rules allow no more, the engine says
  /// why it cannot be played. A Character goes to [spot], or to the first free
  /// one. Returns whether the match has been asked.
  bool _play(String card, {int? spot}) {
    final active = widget.active;
    final GameRules(:fullBoard, :maxCharacters) = widget.catalog.rules;
    final definition = active.bottomBoard.visibleHand
        ?.where((c) => c.instanceId == card)
        .map((c) => widget.catalog.require(c.cardId))
        .firstOrNull;
    final needsRoom =
        definition?.type == .character &&
        active.allows(.play, widget.catalog) &&
        (active.legalHints == null ||
            active.legalHints!.playableHandIds.contains(card)) &&
        fullBoard != .refuse &&
        active.bottomBoard.characters.length >= maxCharacters;
    if (needsRoom) {
      // Its preview would be over the Characters that are to be tapped.
      context.read<TableCubit>().clearSelection();
      setState(() {
        _roomFor = card;
        _unconfirmed = null;
      });
      return false;
    }
    unawaited(
      context.read<TableCubit>().submitAction(
        active.isViewerDefending
            ? PlayCounterCardAction(handInstanceId: card)
            : PlayCardAction(handInstanceId: card, spot: spot),
      ),
    );
    return true;
  }

  /// Puts the Character that the match asks about on [spot].
  void _place(ChooseOptionPrompt placed, int spot) {
    final index = placed.spots!.indexOf(spot);
    if (index < 0 || _isPaused) return;
    unawaited(
      context.read<TableCubit>().submitAction(
        ChooseOptionAction(index, spot: spot),
      ),
    );
    _pauseTaps();
  }

  /// Plays the chosen card of the hand to [spot].
  void _playTo(int spot) {
    if (placedIn(widget.active) case final placed?) {
      return _place(placed, spot);
    }
    final card = widget.active.selectedHandInstanceId;
    if (card != null && !_isPaused) _play(card, spot: spot);
  }

  /// Plays [card] of the hand with one tap.
  void _playAtOnce(String card) {
    if (!_isPaused && _play(card)) _pauseTaps();
  }

  void _handleBoardCardTap(String instanceId) {
    if (_isPaused) return;
    final active = widget.active;
    if (_roomFor != null) {
      if (active.bottomBoard.characters.any(
        (c) => c.instanceId == instanceId,
      )) {
        _tapOne(instanceId);
      }
      return;
    }
    // Where a picker has all candidates, only it keeps what is chosen.
    final asked = askedOf(active);
    if (placedIn(active) case final placed?) {
      final board = active.bottomBoard;
      final index = board.characters.indexWhere(
        (card) => card.instanceId == instanceId,
      );
      if (index >= 0) _place(placed, board.characterSpots[index]);
      return;
    }
    if (asked is SelectTargetsPrompt && tappedOn(active) == null) return;
    if (asked case final SelectTargetsPrompt prompt
        when prompt.maxTargets > 1) {
      if (prompt.candidateInstanceIds.contains(instanceId)) {
        _toggleMultiTarget(instanceId, prompt: prompt);
      }
      return;
    }
    if (_held > 0) return _giveHeld(instanceId);
    if (active.attachingEnergy) {
      final hints = hintsOf(active, widget.catalog);
      if (!hints.energyTargetIds.contains(instanceId)) return;
      if (_canGive(instanceId)) {
        setState(() => _givingTo = instanceId == _givingTo ? null : instanceId);
        return;
      }
    }
    _tapOne(instanceId);
  }

  void _toggleMultiTarget(
    String instanceId, {
    required SelectTargetsPrompt prompt,
  }) {
    final SelectTargetsPrompt(:candidateInstanceIds, :minTargets, :maxTargets) =
        prompt;
    var isAdded = false;
    setState(() {
      if (_pendingMultiTargets.contains(instanceId)) {
        _pendingMultiTargets.remove(instanceId);
      } else if (_pendingMultiTargets.length < maxTargets &&
          _fitTogether([..._pendingMultiTargets, instanceId])) {
        _pendingMultiTargets.add(instanceId);
        isAdded = true;
      }
    });
    if (isAdded &&
        !isOrderedBy(prompt) &&
        _isOneTap(.several) &&
        isFullChoice(
          _pendingMultiTargets,
          candidates: candidateInstanceIds,
          min: minTargets,
          max: maxTargets,
          fits: _fitTogether,
        )) {
      _confirmMultiTargets();
      _pauseTaps();
    }
  }

  void _confirmMultiTargets() {
    final chosen = List<String>.of(_pendingMultiTargets);
    setState(_pendingMultiTargets.clear);
    unawaited(
      context.read<TableCubit>().submitAction(
        SelectTargetsAction(targetInstanceIds: chosen),
      ),
    );
  }

  /// Whether the effect that asks can take all of [ids].
  bool _fitTogether(List<String> ids) => switch (askedOf(widget.active)) {
    SelectTargetsPrompt(pendingEffect: TargetedEffect(:final target)) =>
      widget.active.projectedState.fitTogether(target, ids, widget.catalog),
    _ => true,
  };
}
