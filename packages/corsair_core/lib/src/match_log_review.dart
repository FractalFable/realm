import 'package:meta/meta.dart';

import 'card_catalog.dart';
import 'game_engine.dart';
import 'game_state.dart';
import 'match_record.dart';
import 'projector.dart';
import 'solo_bot.dart';

/// What the bot would have done in place of somebody else.
@immutable
class const OtherMove({
  /// The action in question, counted from 1.
  required final int step,
  required final int turn,
  required final PlayerSeat seat,

  /// What the log says about the action that was played.
  required final String played,

  /// What the log would have said about that of the bot.
  required final String bot,
});

/// Reads the private logs of matches, for whoever looks into them.
class const MatchLogReview(final CardCatalog catalog) {
  /// The whole match in lines, as it happened. Needs none of the cards.
  static List<String> transcript(MatchRecord log) {
    final seats = {'P1': log.p1Handle, 'P2': log.p2Handle};
    final problems = <int, List<MatchProblem>>{};
    for (final problem in log.problems) {
      (problems[problem.step] ??= []).add(problem);
    }
    final marks = {for (final mark in log.marks) mark.step};
    String told(MatchProblem problem) => [
      '!! ${problem.kind.name}: ${problem.text}',
      ?problem.action?.toJson(),
    ].join(' ');
    return [
      '${log.id}: ${seats.entries.map((e) => '${e.key} is ${e.value}').join(', ')}',
      'Began ${DateTime.fromMillisecondsSinceEpoch(log.startedAt, isUtc: true).toIso8601String()}',
      for (final versions in log.versions)
        [
          if (versions.step > 0) 'From #${versions.step}:',
          versions.line,
        ].join(' '),
      if (log.note case final note?) 'The player says: $note',
      for (final mark in log.marks) _marked(mark),
      for (final (i, step) in log.steps.indexed) ...[
        for (final line in step.bot?.lines ?? const <String>[])
          '#$i ${_time(step.at)}  ~ $line',
        for (final line in step.log) '#$i ${_time(step.at)}  $line',
        for (final problem in problems[i] ?? const <MatchProblem>[])
          '#$i ${_time(step.at)}  ${told(problem)}',
        if (marks.contains(i))
          '#$i ${_time(step.at)}  >> The player marked this moment.',
      ],
      for (final problem in log.problems)
        if (problem.step >= log.steps.length)
          '#${problem.step}  ${told(problem)}',
    ];
  }

  static String _marked(MatchMark mark) => [
    'The player marked #${mark.step}',
    if (mark.turn case final turn?) 'in turn $turn',
    'at ${_time(mark.at)}.',
  ].join(' ');

  static String _time(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    return '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';
  }

  /// Each state of the match when it is played again with [catalog], or fewer if
  /// an action is refused now.
  List<GameState> replay(MatchRecord log) {
    final engine = GameEngine(catalog);
    final record = log.record;
    var state = engine
        .createMatch(
          matchId: record.matchId,
          p1Deck: record.p1Deck,
          p2Deck: record.p2Deck,
          seed: record.seed,
          terms: record.terms,
        )
        .valueOrNull;
    final states = [?state];
    for (final ReplayActionEntry(:actor, :action) in record.actions) {
      if (state == null) {
        break;
      }
      state = engine.replayAction(state, actor, action).valueOrNull;
      if (state != null) {
        states.add(state);
      }
    }
    return states;
  }

  /// The first action after which [states] are not what the log says, or that
  /// the log does not know. `null` if the match goes the same way today.
  static int? differsAt(MatchRecord log, List<GameState> states) {
    for (final (i, step) in log.steps.indexed) {
      if (i >= states.length || matchChecksum(states[i]) != step.check) {
        return i;
      }
    }
    final known = log.steps.length;
    return known <= log.record.actions.length ? known : null;
  }

  /// Where a bot of [difficulty] would have played otherwise than the people in
  /// the match, or whoever sat at one of [seats]. Shows what it could learn.
  /// Stops where the match goes another way today.
  List<OtherMove> otherMoves(
    MatchRecord log, {
    Set<PlayerSeat>? seats,
    BotDifficulty difficulty = .tactical,
  }) {
    final people =
        seats ??
        (_isLocal(log) ? const {PlayerSeat.p1} : {...PlayerSeat.values});
    final states = replay(log);
    final known = differsAt(log, states) ?? states.length;
    final engine = GameEngine(catalog);
    final bot = SoloBot(catalog, difficulty: difficulty);
    // Not to block or counter leaves no line of its own.
    String told(GameState before, GameState? after, GameAction action) =>
        after?.log.skip(before.log.length).firstOrNull?.fullMessage ??
        '${action.toJson()}';
    // A bot never chooses the place of a Character, which changes nothing.
    // Nor does it matter which card of a search is taken first.
    String move(GameAction action) => switch (action) {
      SelectRevealedCardsAction(:final chosenInstanceIds) =>
        '${[...chosenInstanceIds]..sort()}',
      _ => '${action.toJson()..remove('spot')}',
    };
    GameAction choice(GameState state, ReplayActionEntry entry) {
      final first = bot.chooseAction(state, entry.actor);
      return entry.action is SelectRevealedCardsAction
          ? engine.wholeSearch(
              state,
              entry.actor,
              first,
              (now) => bot.chooseAction(now, entry.actor),
            )
          : first;
    }

    return [
      for (final (i, entry) in log.record.actions.indexed)
        if (i + 1 < known &&
            people.contains(entry.actor) &&
            !asksForSpot(states[i].pendingPrompt) &&
            engine.legalActions(states[i], entry.actor).length > 1)
          if (choice(states[i], entry) case final other
              when move(other) != move(entry.action))
            OtherMove(
              step: i + 1,
              turn: states[i].turnNumber,
              seat: entry.actor,
              played: told(states[i], states[i + 1], entry.action),
              bot: told(
                states[i],
                engine.applyAction(states[i], entry.actor, other).valueOrNull,
                other,
              ),
            ),
    ];
  }

  /// Whether only Player 1 is a person. Each match against a bot has its
  /// difficulty, while its mode can be the name of a part of the app. In a try,
  /// the person can be either of them.
  static bool _isLocal(MatchRecord log) =>
      log.mode != MatchRecord.tryMode &&
      (log.difficulty != null || log.mode == _practice);

  /// The mode in which the opponent only passes.
  static const _practice = 'goldfish';

  /// The mode in which one person played both sides.
  static const _bothSides = 'bothSides';

  /// Numbers about [logs] in lines: how matches end, and how often Leaders and
  /// cards win. Cards only count where the match still goes the same way. Counts
  /// each match once, and none where the opponent only passed, one person had
  /// both sides, or that was a try.
  List<String> statistics(Iterable<MatchRecord> logs) {
    final ends = <String, int>{};
    final leaders = <String, _Tally>{};
    final decks = <String, _Tally>{};
    final played = <String, _Tally>{};
    final first = _Tally();
    var (turns, withTurns, unread) = (0, 0, 0);
    final counted = [
      for (final log in logs)
        if (!const {
          _practice,
          _bothSides,
          MatchRecord.tryMode,
        }.contains(log.mode))
          log,
    ];
    final all = {for (final log in counted) log.id}.length;
    // A match can be in several files, saved before and after its end.
    final ended = {
      for (final log in counted)
        if (log.result case final result?) log.id: (log, result),
    };
    for (final (log, result) in ended.values) {
      if (result.turns > 0) {
        turns += result.turns;
        withTurns++;
      }
      ends.update(
        result.reason?.name ?? 'without a winner',
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      final winner = result.winner;
      final states = replay(log);
      final isSame = differsAt(log, states) == null && result.fits(states.last);
      if (winner == null) {
        continue;
      }
      for (final seat in PlayerSeat.values) {
        final deck = seat == .p1 ? log.record.p1Deck : log.record.p2Deck;
        final won = seat == winner;
        (leaders[deck.leaderId] ??= _Tally()).add(won: won);
        for (final id in {for (final entry in deck.mainDeck) entry.cardId}) {
          (decks[id] ??= _Tally()).add(won: won);
        }
        if (isSame) {
          for (final id in _playedBy(seat, states.last)) {
            (played[id] ??= _Tally()).add(won: won);
          }
        }
      }
      if (isSame) {
        first.add(won: states.last.firstPlayer == winner);
      } else {
        unread++;
      }
    }
    if (ended.isEmpty) {
      return ['$all matches, none of them finished.'];
    }
    String name(String id) => catalog[id]?.nameWithId ?? id;
    Iterable<String> table(Map<String, _Tally> tallies) => [
      for (final MapEntry(key: id, value: tally)
          in tallies.entries.toList()..sort((a, b) {
            final byCount = b.value.matches.compareTo(a.value.matches);
            return byCount != 0 ? byCount : a.key.compareTo(b.key);
          }))
        '  ${name(id)}: $tally',
    ];
    return [
      '$all matches, ${ended.length} finished',
      if (withTurns > 0)
        'Turns on average: ${(turns / withTurns).toStringAsFixed(1)}',
      if (unread > 0)
        'Only by deck and result, as they go another way today: $unread',
      'How they ended:',
      for (final MapEntry(key: end, value: count) in ends.entries)
        '  $end: $count',
      'Who went first: $first',
      'Leaders:',
      ...table(leaders),
      'Cards when played:',
      ...table(played),
      'Cards when in the deck:',
      ...table(decks),
    ];
  }

  static Set<String> _playedBy(PlayerSeat seat, GameState end) {
    final board = end.boardOf(seat);
    final ids = {
      for (final cards in [
        board.characters,
        [?board.stage],
        board.hand,
        board.deck,
        board.life,
        board.trash,
      ])
        for (final card in cards) card.instanceId: card.cardId,
    };
    return {
      for (final entry in end.log)
        if (const {
          'cardPlayed',
          'counterPlayed',
          'counterEventPlayed',
        }.contains(entry.type))
          ?ids[entry.sourceInstanceId],
    };
  }

  /// What is wrong in [logs], in lines: problems that the app found, notes of
  /// players, and matches that go another way today.
  List<String> problems(Iterable<MatchRecord> logs) => [
    for (final log in logs) ...[
      if (log.note case final note?) '${log.id}: the player says: $note',
      for (final mark in log.marks) '${log.id}: ${_marked(mark)}',
      for (final problem in log.problems)
        '${log.id} #${problem.step}: ${problem.kind.name}: ${problem.text}',
      if (differsAt(log, replay(log)) case final step?)
        '${log.id} #$step: goes another way now. ${_whyOther(log)}',
    ],
  ];

  String _whyOther(MatchRecord log) =>
      log.problems.any((problem) => problem.kind == .changed)
      ? 'It already did when this log was made.'
      : cardsChecksum(catalog, [log.record.p1Deck, log.record.p2Deck]) ==
            log.cards
      ? 'Its cards are the same, so the rules have changed.'
      : 'A card of its decks has changed since then, or is missing here.';
}

class _Tally {
  int matches = 0;
  int wins = 0;

  void add({required bool won}) {
    matches++;
    if (won) {
      wins++;
    }
  }

  @override
  String toString() => matches == 0
      ? 'no matches'
      : 'won $wins of $matches (${(100 * wins / matches).round()}%)';
}
