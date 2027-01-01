import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:realm_ui/realm_ui.dart';

import '../../cubit/table_state.dart';
import 'table_messages.dart';

/// How long the player whose move it is may still take, and the whole game, in
/// [style] until it gets close. `null` without a limit.
Widget? tableClocks(
  TableActive active,
  int Function()? nowMs, {
  required TextStyle style,
  bool isBelowOpponent = false,

  /// Whether they are below each other.
  bool isNarrow = false,
}) {
  final turn = _turnClock(
    active,
    nowMs,
    style: style,
    isBelowOpponent: isBelowOpponent,
  );
  final game = _gameClock(active, nowMs, style: style);
  return turn == null || game == null
      ? turn ?? game
      : Flex(
          direction: isNarrow ? .vertical : .horizontal,
          mainAxisSize: .min,
          spacing: isNarrow ? 0 : 8,
          children: [turn, game],
        );
}

/// How long a game of a tournament may still take, and then how many turns.
Widget? _gameClock(
  TableActive active,
  int Function()? nowMs, {
  required TextStyle style,
}) {
  final deadline = active.gameDeadline;
  if (deadline == null || active.projectedState.isGameOver) return null;
  if (deadline.lastTurn case final last?) {
    final left = math.max(1, last - active.projectedState.turnNumber + 1);
    final text = left == 1 ? 'Last turn' : '$left turns left';
    return Semantics(
      container: true,
      liveRegion: true,
      label: '$text, within five minutes. Then whoever has more Life wins',
      excludeSemantics: true,
      // These turns have a time limit, too.
      child: DeadlineClock(
        deadlineMs: deadline.deadlineMs,
        nowMs: nowMs,
        builder: (context, seconds) => HeaderBadge(
          key: const ValueKey('corsair_game_clock'),
          label: '$text · ${_clockText(seconds)}',
          background: context.colors.danger,
          foreground: context.colors.onDanger,
        ),
      ),
    );
  }
  return DeadlineClock(
    deadlineMs: deadline.deadlineMs,
    nowMs: nowMs,
    builder: (context, seconds) {
      final time = _clockText(seconds);
      return Semantics(
        container: true,
        label: 'Time left for the game: $time',
        excludeSemantics: true,
        child: Row(
          key: const ValueKey('corsair_game_clock'),
          mainAxisSize: .min,
          spacing: 3,
          children: [
            Icon(
              RealmIcons.hourglass,
              size: style.fontSize,
              color: style.color,
            ),
            Text(
              time,
              style: style.copyWith(fontFeatures: const [.tabularFigures()]),
            ),
          ],
        ),
      );
    },
  );
}

/// How long the player whose move it is may still take, in [style] until it gets
/// close. `null` without a limit.
Widget? _turnClock(
  TableActive active,
  int Function()? nowMs, {
  required TextStyle style,

  /// Whether it is below the name of the opponent, so that the time of the other
  /// player needs a name.
  bool isBelowOpponent = false,
}) {
  final deadline = active.turnDeadline;
  if (deadline == null || active.projectedState.isGameOver) return null;
  final isOwn = deadline.seat == active.projectedState.viewer.seat;
  final who = isOwn ? 'you' : active.handleOf(deadline.seat);
  return DeadlineClock(
    deadlineMs: deadline.deadlineMs,
    nowMs: nowMs,
    builder: (context, seconds) {
      final time = _clockText(seconds);
      final text = isBelowOpponent && deadline.seat == active.bottomSeat
          ? '${isOwn ? 'You' : active.bottomHandle}: $time'
          : time;
      if (seconds > _lowSeconds) {
        return Semantics(
          container: true,
          label: 'Time left for $who: $time',
          excludeSemantics: true,
          child: Row(
            key: const ValueKey('corsair_turn_clock'),
            mainAxisSize: .min,
            spacing: 3,
            children: [
              Icon(RealmIcons.clock, size: style.fontSize, color: style.color),
              Text(
                text,
                // No wider or narrower each second.
                style: style.copyWith(fontFeatures: const [.tabularFigures()]),
              ),
            ],
          ),
        );
      }
      return Semantics(
        container: true,
        // Read once, and not again each second.
        liveRegion: isOwn,
        label: isOwn
            ? 'Less than a minute left, or you lose'
            : 'Less than a minute left for $who',
        excludeSemantics: true,
        child: HeaderBadge(
          key: const ValueKey('corsair_turn_clock'),
          label: isOwn ? '$time or you lose' : text,
          background: context.colors.danger,
          foreground: context.colors.onDanger,
        ),
      );
    },
  );
}

/// From when on the time that is left stands out.
const _lowSeconds = 60;

String _clockText(int seconds) =>
    '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
