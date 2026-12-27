import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import '../card_catalog.dart';
import '../game_state.dart';
import '../planning_bot.dart';

/// A moment in a played match, and how that match ended.
@immutable
class const TrainingPosition({
  /// Which decks were playing, so that a better deck is not taken for a better
  /// position. Any number that is the same for the same decks and turn order.
  required final int matchup,

  /// The Leader of the player whose turn it is, and what that player has: one
  /// number for each of [PositionFeature.values].
  required final String leader,
  required final List<double> own,

  /// The same for the other player.
  required final String otherLeader,
  required final List<double> other,

  /// Whether the player whose turn it is won.
  required final bool won,

  /// Card IDs in hand and in play, of the player whose turn it is and of the
  /// other one.
  final List<String> ownHand = const [],
  final List<String> ownPlay = const [],
  final List<String> otherHand = const [],
  final List<String> otherPlay = const [],
}) {
  /// What stands out in [state], when [winner] is known.
  factory TrainingPosition.of(
    GameState state,
    CardCatalog catalog, {
    required int matchup,
    required PlayerSeat winner,
  }) {
    final seat = state.activePlayer;
    List<String> idsOf(List<CardInstance> cards) => [
      for (final card in cards) card.cardId,
    ];
    final own = state.boardOf(seat);
    final other = state.boardOf(seat.opponent);
    return TrainingPosition(
      matchup: matchup,
      leader: own.leader.cardId,
      own: PositionFeature.of(state, seat, catalog),
      otherLeader: other.leader.cardId,
      other: PositionFeature.of(state, seat.opponent, catalog),
      ownHand: idsOf(own.hand),
      ownPlay: idsOf(own.characters),
      otherHand: idsOf(other.hand),
      otherPlay: idsOf(other.characters),
      won: winner == seat,
    );
  }
}

/// Finds out from played matches what is worth how much.
///
/// It takes the start of every turn of every match, and looks for the numbers
/// that would have told best who was going to win. A thing that losers have
/// too much of gets worth less, and one that winners have gets worth more. It
/// does so for all decks together, and for each Leader as far as the matches
/// say that something else is true there.
class const BotTrainer({
  /// How much the matches have to say before a number moves away from where it
  /// started.
  final double caution = 20,

  /// The same for how far a Leader is from the rest.
  final double leaderCaution = 150,

  /// The same for how much a single card differs from others.
  final double cardCaution = 300,

  final int steps = 300,
}) {
  static final int _features = PositionFeature.values.length;

  /// The weights that explain [positions] best, close to [start] where they
  /// say little.
  PlanningWeights learn(
    List<TrainingPosition> positions, {
    PlanningWeights? start,
  }) {
    final from = start ?? PlanningWeights.blank;
    final leaders = {
      for (final p in positions) ...[p.leader, p.otherLeader],
      ...from.leaders.keys,
    }.toList();
    final matchups = {for (final p in positions) p.matchup}.toList();
    // One block for all, one for each Leader, then the matchups.
    final block = 2 * _features;
    final blockOf = {
      for (final (i, leader) in leaders.indexed) leader: (i + 1) * block,
    };
    final firstMatchup = (leaders.length + 1) * block;
    final matchupAt = {
      for (final (i, matchup) in matchups.indexed) matchup: firstMatchup + i,
    };
    final firstCard = firstMatchup + matchups.length;
    final cards = {
      for (final p in positions) ...[
        ...p.ownHand,
        ...p.ownPlay,
        ...p.otherHand,
        ...p.otherPlay,
      ],
      ...from.cards.keys,
    }.toList();
    final cardAt = {for (final (i, id) in cards.indexed) id: firstCard + 2 * i};
    final cardsIn = [
      for (final p in positions)
        (
          Int32List.fromList([
            for (final id in p.ownHand) cardAt[id]!,
            for (final id in p.ownPlay) cardAt[id]! + 1,
          ]),
          Int32List.fromList([
            for (final id in p.otherHand) cardAt[id]!,
            for (final id in p.otherPlay) cardAt[id]! + 1,
          ]),
        ),
    ];
    final count = firstCard + 2 * cards.length;
    final prior = Float64List(count);
    void put(int at, PlanningWeights weights, [PlanningWeights? less]) {
      for (var i = 0; i < _features; i++) {
        prior[at + i] = weights.now[i] - (less?.now[i] ?? 0);
        prior[at + _features + i] = weights.next[i] - (less?.next[i] ?? 0);
      }
    }

    put(0, from);
    for (final MapEntry(:key, :value) in from.leaders.entries) {
      put(blockOf[key]!, value, from);
    }

    for (final MapEntry(:key, :value) in from.cards.entries) {
      prior[cardAt[key]!] = value.hand;
      prior[cardAt[key]! + 1] = value.play;
    }

    // Steps are the same size for all, so the things must be too.
    final size = Float64List(block);
    for (final position in positions) {
      for (var i = 0; i < _features; i++) {
        size[i] += position.own[i] * position.own[i];
        size[_features + i] += position.other[i] * position.other[i];
      }
    }
    for (var i = 0; i < block; i++) {
      size[i] = size[i] == 0 ? 1 : math.sqrt(size[i] / positions.length);
    }
    double sizeAt(int i) => i < firstMatchup ? size[i % block] : 1;
    for (var i = 0; i < count; i++) {
      prior[i] *= sizeAt(i);
    }

    final weights = Float64List.fromList(prior);
    final slope = Float64List(count);
    // Adam: steps of about the same size for each number.
    final mean = Float64List(count);
    final spread = Float64List(count);
    final row = Float64List(block);
    for (var step = 1; step <= steps; step++) {
      slope.fillRange(0, count, 0);
      for (final (p, position) in positions.indexed) {
        final (mine, theirs) = cardsIn[p];
        final now = blockOf[position.leader]!;
        final next = blockOf[position.otherLeader]!;
        final matchup = matchupAt[position.matchup]!;
        var sum = weights[matchup];
        for (var i = 0; i < _features; i++) {
          final j = _features + i;
          row[i] = position.own[i] / size[i];
          row[j] = -position.other[i] / size[j];
          sum +=
              row[i] * (weights[i] + weights[now + i]) +
              row[j] * (weights[j] + weights[next + j]);
        }
        for (final card in mine) {
          sum += weights[card];
        }
        for (final card in theirs) {
          sum -= weights[card];
        }
        final miss = 1 / (1 + math.exp(-sum)) - (position.won ? 1 : 0);
        for (var i = 0; i < _features; i++) {
          final j = _features + i;
          slope[i] += miss * row[i];
          slope[now + i] += miss * row[i];
          slope[j] += miss * row[j];
          slope[next + j] += miss * row[j];
        }
        for (final card in mine) {
          slope[card] += miss;
        }
        for (final card in theirs) {
          slope[card] -= miss;
        }
        slope[matchup] += miss;
      }
      final pace = .03 * (1 - step / (steps + 1));
      for (var i = 0; i < count; i++) {
        final g =
            slope[i] +
            (weights[i] - prior[i]) *
                (i < block
                    ? caution
                    : i < firstMatchup
                    ? leaderCaution
                    : i < firstCard
                    ? 2
                    : cardCaution);
        mean[i] = .9 * mean[i] + .1 * g;
        spread[i] = .99 * spread[i] + .01 * g * g;
        weights[i] -=
            pace *
            (mean[i] / (1 - math.pow(.9, step))) /
            (math.sqrt(spread[i] / (1 - math.pow(.99, step))) + 1e-9);
      }
    }

    PlanningWeights at(int? first) {
      double of(int i) =>
          (weights[i] + (first == null ? 0 : weights[first + i])) / size[i];
      return PlanningWeights(
        now: [for (var i = 0; i < _features; i++) of(i)],
        next: [for (var i = 0; i < _features; i++) of(_features + i)],
        leaders: first != null
            ? const {}
            : {for (final leader in leaders) leader: at(blockOf[leader])},
        cards: first != null
            ? const {}
            : {
                for (final MapEntry(:key, :value) in cardAt.entries)
                  key: (hand: weights[value], play: weights[value + 1]),
              },
      );
    }

    return at(null);
  }
}
