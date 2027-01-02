part of '../game_engine.dart';

/// The entries of the log, and the end of the match.
extension _Log on GameEngine {
  /// What [change] makes of [state], with a log if this engine writes one.
  GameState _logged(
    GameState state,
    GameState Function(GameState state) change,
  ) => _finishLog(change(writesLog ? _writer.begin(state) : state));

  GameState _finishLog(GameState state) =>
      state.mark == null ? state : _writer.end(_writer.catchUp(state));

  GameState _finishMatch(
    GameState state, {
    required PlayerSeat winner,
    required EndReason reason,
    required PlayerSeat actor,
    required String message,
  }) {
    final ended = state.copyWith(
      phase: .gameOver,
      clearBattle: true,
      clearPrompt: true,
      pendingTriggers: const [],
      pendingRemovals: const [],
      winner: winner,
      endReason: reason,
    );
    return _appendLog(
      ended,
      actor: actor,
      type: 'matchEnded',
      kind: 'matchLifecycle',
      message: message,
    );
  }

  GameState _bumpSeq(GameState state) =>
      state.copyWith(sequence: state.sequence + 1);

  /// Adds an entry, and after it others for what has changed besides that.
  /// See [MatchLogWriter.catchUp] for [explained] and [explainsEnergy].
  GameState _appendLog(
    GameState state, {
    required PlayerSeat? actor,
    required String type,
    required String message,
    String? kind,
    String? sourceInstanceId,
    List<String> targetInstanceIds = const [],
    String? abilityId,
    String? hidden,
    PlayerSeat? hiddenFor,
    List<CardInstance> revealed = const [],
    Set<String> explained = const {},
    bool explainsEnergy = false,
  }) => state.mark == null
      ? state
      : _writer.catchUp(
          state.copyWith(
            log: [
              ...state.log,
              GameLogEntry(
                sequence: state.sequence,
                turnNumber: state.turnNumber,
                actor: actor,
                type: type,
                message: message,
                kind: kind,
                // Empty if the card is hidden again ([PendingTrigger.withoutCard]).
                sourceInstanceId: sourceInstanceId == ''
                    ? null
                    : sourceInstanceId,
                targetInstanceIds: targetInstanceIds,
                abilityId: abilityId,
                hidden: hidden,
                hiddenFor: hidden == null ? null : hiddenFor,
                revealedCardIds: [for (final card in revealed) card.cardId],
              ),
            ],
          ),
          actor: actor,
          sourceInstanceId: sourceInstanceId,
          explained: explained,
          explainsEnergy: explainsEnergy,
        );

  String _namesOf(List<CardInstance> cards) => !writesLog
      ? ''
      : joinInWords([for (final c in cards) catalog.of(c).nameWithId]);

  /// The card [id] in play with its power, as in "Name (AB01-001, 5000)".
  String _withPower(GameState state, String id) => !writesLog
      ? ''
      : switch (state.findInPlay(id)) {
          (final seat, final card) => switch (catalog.of(card)) {
            final def =>
              '${def.name} (${def.printedId}, '
                  '${state.effectivePower(seat, card, catalog)})',
          },
          null => 'a card',
        };

  String _powerNow(GameState state, String id) => !writesLog
      ? ''
      : switch (state.findInPlay(id)) {
          (final seat, final card) =>
            '. ${catalog.of(card).nameWithId} now has '
                '${state.effectivePower(seat, card, catalog)} power',
          null => '',
        };

  /// What the log calls the ability of [card] with [trigger]. Cards print "Main"
  /// for what an Event does when it is played.
  String _abilityOf(AbilityTrigger trigger, CardDefinition card) {
    final name = switch (trigger) {
      .onPlay when card.type == .event => '[Main]',
      .onPlay => '[On Play]',
      .whenAttacking => '[When Attacking]',
      .onBlock => '[On Block]',
      .onKO => '[On ${catalog.words.knockedOut}]',
      .activateMain => '[Activate: Main]',
      .counter => '[${catalog.words.counter}]',
      .lifeTrigger => '[${catalog.words.trigger}]',
      .endOfTurn => '[End of Turn]',
      .yourTurnAura => '[Start of Turn]',
      .onOpponentAttack => "[On Opponent's Attack]",
      .onAttacked => '[When Attacked]',
      .endOfOpponentTurn => "[End of Opponent's Turn]",
      .onGameStart => '[Start of Game]',
      _ => 'An ability',
    };
    return '$name of ${card.nameWithId}';
  }

  /// [state] after its player did not use the optional ability of [trigger].
  GameState _declined(GameState state, PendingTrigger trigger) {
    final card = catalog.require(trigger.sourceCardId);
    final isPublic = state.findInPlay(trigger.sourceInstanceId) != null;
    final text =
        '${trigger.controller.name.toUpperCase()} did not use '
        '${_abilityOf(trigger.trigger, card)}.';
    return _appendLog(
      state,
      actor: trigger.controller,
      type: 'abilityDeclined',
      kind: 'ability',
      sourceInstanceId: isPublic ? trigger.sourceInstanceId : null,
      message: isPublic ? text : '',
      hidden: isPublic ? null : text,
      hiddenFor: trigger.controller,
    );
  }

  /// Notes for the hidden part of the log why something did not happen.
  void _note(GameState state, String cardId, String abilityId, String why) =>
      state.mark?.notes.add(
        '${catalog.require(cardId).nameWithId} ($abilityId) did nothing: $why',
      );
}
