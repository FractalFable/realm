part of 'game_table_screen.dart';

/// Lets a tap on a card count at once or only choose it, as the player wants it
/// for each [TapChoice].
mixin _TapChoices on State<_ActivePlaymat> {
  /// As long as the second tap of a double tap can take.
  static const _doubleTap = Duration(milliseconds: 400);

  /// How long an answer of the server that got lost keeps the cards from being
  /// tapped.
  static const _patience = Duration(seconds: 2);

  /// The card that is chosen for something that one card is enough for, until
  /// the player confirms it.
  ({TapChoice choice, String id})? _unconfirmed;
  Timer? _pause;
  Timer? _answer;

  /// The card of the hand that waits until a Character has made room for it.
  String? _roomFor;

  bool _isOneTap(TapChoice choice) => LookScope.of(context).isOneTap(choice);

  /// Whether a tap is not meant, because the one before has already done
  /// something, and what is below the pointer now may be something else.
  bool get _isPaused =>
      (_pause?.isActive ?? false) || (_answer?.isActive ?? false);

  /// The first of what may be two taps has done something.
  void _pauseTaps() {
    _pause?.cancel();
    _pause = Timer(_doubleTap, () {});
    // A match on this device has already answered.
    if (widget.active.mode != .online) return;
    _answer?.cancel();
    _answer = Timer(_patience, () {});
  }

  @override
  void didUpdateWidget(covariant _ActivePlaymat oldWidget) {
    super.didUpdateWidget(oldWidget);
    final active = widget.active;
    final before = oldWidget.active;
    if (!identical(active.projectedState, before.projectedState) ||
        active.errorBanner != null) {
      _answer?.cancel();
    }
    if (active.projectedState.sequence != before.projectedState.sequence ||
        _unconfirmed?.choice == .attack &&
            active.selectedAttackerInstanceId !=
                before.selectedAttackerInstanceId) {
      _unconfirmed = null;
    }
  }

  @override
  void dispose() {
    _pause?.cancel();
    _answer?.cancel();
    super.dispose();
  }

  /// What a tap on the card [id] of the table would do for good, or `null`.
  TapChoice? _choiceOn(String id) {
    final active = widget.active;
    if (_roomFor != null) return .makeRoom;
    if (_askedOf(active) case final asked?) {
      return asked is SelectTargetsPrompt &&
              asked.candidateInstanceIds.contains(id)
          ? .target
          : null;
    }
    final hints = _resolveHints(active, widget.catalog);
    if (active.isViewerDefending) {
      return active.projectedState.battle?.step == .block &&
              hints.blockerIds.contains(id)
          ? .block
          : null;
    }
    final targets =
        hints.attackTargetsByAttacker[active.selectedAttackerInstanceId];
    return targets != null && targets.contains(id) ? .attack : null;
  }

  /// A tap on the card [id], for which one card is enough.
  void _tapOne(String id) {
    final choice = _choiceOn(id);
    if (choice == null) {
      unawaited(context.read<TableCubit>().tapBoardTarget(id));
    } else if (_isOneTap(choice) || _unconfirmed == (choice: choice, id: id)) {
      _do(choice, id);
    } else {
      setState(() => _unconfirmed = (choice: choice, id: id));
    }
  }

  void _do(TapChoice choice, String id) {
    final cubit = context.read<TableCubit>();
    final card = _roomFor;
    setState(() {
      _unconfirmed = null;
      _roomFor = null;
    });
    unawaited(
      choice == .makeRoom && card != null
          ? cubit.submitAction(
              PlayCardAction(
                handInstanceId: card,
                trashCharacterInstanceId: id,
              ),
            )
          : cubit.tapBoardTarget(id),
    );
  }

  /// Confirms the card that is chosen, if there is one.
  Widget? get _confirmButton => switch (_unconfirmed) {
    (:final choice, :final id) => Semantics(
      identifier: 'corsair_confirm_tap',
      child: InkButton(
        key: const ValueKey('corsair_confirm_tap'),
        onPressed: () => _do(choice, id),
        child: const Text('Confirm'),
      ),
    ),
    null => null,
  };
}
