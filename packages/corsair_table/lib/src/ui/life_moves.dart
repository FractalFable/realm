import 'dart:math' as math;

import 'package:corsair_core/corsair_core.dart';

/// Which cards of a player left their Life, or came to it, in one step.
///
/// Nobody may know which card a face-down Life card is, so it has another ID
/// there than anywhere else. What tells is how many there are, and the log.
class LifeMoves {
  factory LifeMoves({
    required ProjectedGameState before,
    required ProjectedGameState after,
    required PlayerSeat seat,
  }) {
    final open = {
      for (final slot in before.boardOf(seat).life)
        if (slot.faceUp) slot.instanceId,
    };
    final elsewhere = <String>{};
    // Each of these entries is about one card.
    var told = 0;
    final events = <bool>[];
    for (final entry in after.log.skip(before.log.length)) {
      final isTold = switch (entry.type) {
        'lifeTaken' || 'lifeAddedToHand' => entry.actor == seat,
        // The attacker did it.
        'lifeBanished' => entry.actor == seat.opponent,
        _ => false,
      };
      if (isTold) told++;
      if (entry.type == 'cardsDrawn' && entry.actor == seat) {
        events.add(false);
      } else if (isTold || entry.kind == 'life') {
        events.add(true);
      }
      if (entry.type == 'cardsWent' || entry.type == 'cardsWentAtRandom') {
        (entry.kind == 'life' ? open : elsewhere).addAll(
          entry.targetInstanceIds,
        );
      } else if (entry.type == 'lifeTriggerActivated') {
        // Without a source it was shown from the hand.
        if (entry.sourceInstanceId case final id?) open.add(id);
      }
    }
    if (before.pendingPrompt case VisiblePrompt(
      prompt: LifeTriggerPrompt(:final lifeCard),
    )) {
      open.add(lifeCard.instanceId);
    }
    final was = _seenIn(before.boardOf(seat));
    final known = _seenIn(after.boardOf(seat))
        .where((id) => open.contains(id) && !was.contains(id))
        .length;
    final change = _countIn(after, seat) - _countIn(before, seat);
    // One can leave while another one comes.
    final left = [-change, known, told].reduce(math.max);
    return LifeMoves._(
      open,
      elsewhere,
      events: events,
      left: left,
      came: change + left,
    );
  }

  new _(
    this._fromLife,
    this._elsewhere, {
    required this._events,
    required this.left,
    required this.came,
  });

  /// While its owner decides on its Trigger, a Life card is in no place. It has
  /// not left before that.
  static int _countIn(ProjectedGameState state, PlayerSeat seat) =>
      state.boardOf(seat).life.length + (_isDeciding(state, seat) ? 1 : 0);

  /// The cards that can be seen outside of Life.
  static Set<String> _seenIn(ProjectedPlayerBoard board) => {
    for (final card in [
      ...board.trash,
      ...board.characters,
      ?board.stage,
      ...?board.visibleHand,
    ])
      card.instanceId,
  };

  static bool _isDeciding(ProjectedGameState state, PlayerSeat seat) =>
      switch (state.pendingPrompt) {
        VisiblePrompt(prompt: LifeTriggerPrompt(:final player)) =>
          player == seat,
        // The opponent can be asked something else, too.
        WaitingOnOpponentPrompt(:final player) when player == seat =>
          state.log
                  .where(
                    (entry) =>
                        entry.actor == seat &&
                        const {
                          'lifeTriggerRevealed',
                          'lifeTriggerActivated',
                          'lifeAddedToHand',
                        }.contains(entry.type),
                  )
                  .lastOrNull
                  ?.type ==
              'lifeTriggerRevealed',
        _ => false,
      };

  final Set<String> _fromLife;
  final Set<String> _elsewhere;

  /// What brought cards to the hand, in its order: `true` stands for Life, and
  /// `false` for a draw.
  final List<bool> _events;

  /// How many cards have left, and have not been found anywhere yet.
  int left;

  /// How many cards have come, and are not known to be from anywhere yet.
  int came;

  /// Whether the card [id], which is new where it is now, was in Life.
  bool take(String id) {
    if (!_fromLife.contains(id)) {
      if (left == 0 || _elsewhere.contains(id)) return false;
    }
    left = math.max(0, left - 1);
    return true;
  }

  /// The cards [ids], which are new in a hand in this order, with those that
  /// came from Life before those that were drawn.
  List<String> lifeFirst(List<String> ids) {
    final life = math.min(left, ids.length);
    // Of how many cards an entry is about, only its words say. So each is about
    // one, and the last of its kind about all others.
    final rest = {true: life, false: ids.length - life};
    final isLife = <bool>[];
    for (final (i, event) in _events.indexed) {
      final isLast = !_events.skip(i + 1).contains(event);
      final count = isLast ? rest[event]! : math.min(1, rest[event]!);
      isLife.addAll(List.filled(count, event));
      rest[event] = rest[event]! - count;
    }
    for (final MapEntry(key: event, value: count) in rest.entries) {
      isLife.addAll(List.filled(count, event));
    }
    return [
      for (final wanted in const [true, false])
        for (final (i, id) in ids.indexed)
          if (isLife[i] == wanted) id,
    ];
  }

  /// How many of at most [count] cards that nobody can see were in Life.
  int takeHidden(int count) {
    final taken = math.min(left, math.max(0, count));
    left -= taken;
    return taken;
  }

  /// Whether a card that has left another place is now in Life. The log says so
  /// if [id] went anywhere else.
  bool put([String? id]) {
    if (came == 0 || _elsewhere.contains(id)) return false;
    came--;
    return true;
  }
}
