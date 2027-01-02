part of 'game_table_screen.dart';

/// The keys of the table, and the log that one of them opens.
mixin _TableShortcuts on _CardMoves, _WatchView {
  bool _actionLogOpen = false;

  /// Whether the log is in a window on top of the table, where there is room.
  bool _actionLogFloats = false;

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
    // Whoever still holds it from something else does not mean the turn.
    const SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
        _onSpaceShortcut,
    const SingleActivator(LogicalKeyboardKey.keyE): _onEnergyShortcut,
    const SingleActivator(LogicalKeyboardKey.keyA, includeRepeats: false):
        _onAllEnergyShortcut,
    const SingleActivator(LogicalKeyboardKey.keyL): _onActionLogShortcut,
    const SingleActivator(LogicalKeyboardKey.keyD, includeRepeats: false):
        _onDeckShortcut,
    const SingleActivator(LogicalKeyboardKey.keyM, includeRepeats: false):
        _onMarkShortcut,
    const SingleActivator(LogicalKeyboardKey.keyF, includeRepeats: false):
        _onWatchViewShortcut,
    const SingleActivator(LogicalKeyboardKey.escape): _onEscapeShortcut,
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
        _onReplayStepShortcut(-1),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
        _onReplayStepShortcut(1),
    const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () =>
        _onReplayTurnShortcut(isBack: true),
    const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () =>
        _onReplayTurnShortcut(isBack: false),
    const SingleActivator(LogicalKeyboardKey.keyP): _onReplayPlayPauseShortcut,
  };

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    return focusContext.widget is EditableText ||
        focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _onSpaceShortcut() {
    if (_isTextInputFocused()) return;
    final active = widget.active;
    final cubit = context.read<TableCubit>();
    if (active.isViewerMainPhase) {
      unawaited(cubit.endTurn());
    } else if (active.isViewerDefending &&
        active.projectedState.battle?.step == .counter) {
      unawaited(cubit.submitAction(const PassCounterStepAction()));
    }
  }

  void _onEnergyShortcut() {
    if (_isTextInputFocused()) return;
    if (_usesPool) {
      _takeEnergy();
      return;
    }
    context.read<TableCubit>().toggleAttachEnergyMode();
  }

  void _onAllEnergyShortcut() {
    if (_isTextInputFocused()) return;
    _onTakeAll?.call();
  }

  void _onActionLogShortcut() {
    if (_isTextInputFocused()) return;
    unawaited(_toggleActionLog());
  }

  void _onDeckShortcut() {
    if (_isTextInputFocused()) return;
    deckOpener(context, widget.active)?.call();
  }

  void _onMarkShortcut() {
    if (_isTextInputFocused()) return;
    final cubit = context.read<TableCubit>();
    if (widget.active.mode == .replay) {
      unawaited(flagReplayStep(context, cubit));
    } else {
      markMoment(context, cubit);
    }
  }

  void _onWatchViewShortcut() {
    if (_isTextInputFocused()) return;
    _toggleWatchView();
  }

  void _onEscapeShortcut() {
    if (_isTextInputFocused()) return;
    if (_onlyCards) return _toggleWatchView();
    _letGo();
  }

  /// Ends whatever the player has begun with a card, without doing it.
  void _letGo() {
    if (_drag.isHeld) return _drag.goBack();
    if (_held > 0) return _putEnergyBack();
    if (_roomFor != null || _unconfirmed != null) {
      setState(() {
        _roomFor = null;
        _unconfirmed = null;
      });
    }
    context.read<TableCubit>().clearSelection();
  }

  void _onReplayStepShortcut(int delta) {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().stepReplay(delta);
  }

  void _onReplayTurnShortcut({required bool isBack}) {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().stepReplayTurn(isBack: isBack);
  }

  void _onReplayPlayPauseShortcut() {
    if (_isTextInputFocused() || widget.active.mode != .replay) return;
    context.read<TableCubit>().toggleReplayAutoPlay();
  }

  Future<void> _toggleActionLog() async {
    if (context.size case final size?
        when _ActivePlaymatState._hasRoomBeside(size) &&
            _planOf(size) == null) {
      setState(() => _actionLogFloats = !_actionLogFloats);
      return;
    }
    if (_actionLogOpen) return;
    _actionLogOpen = true;
    try {
      final active = widget.active;
      await showActionLogSheet(
        context,
        match: active.projectedState,
        p1Handle: active.p1Handle,
        p2Handle: active.p2Handle,
        viewerSeat: active.ownSeat,
        catalog: widget.catalog,
        artBuilder: CardArtScope.maybeOf(context),
        storage: widget.storage,
        updates: context
            .read<TableCubit>()
            .stream
            .where((state) => state is TableActive)
            .map((state) => (state as TableActive).projectedState),
      );
    } finally {
      _actionLogOpen = false;
    }
  }
}
