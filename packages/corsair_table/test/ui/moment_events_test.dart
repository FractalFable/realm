import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_looks/corsair_looks.dart';
import 'package:corsair_table/src/ui/moment_events.dart';
import 'package:flutter_test/flutter_test.dart';

import 'moment_matches.dart';

/// Which moments of cards are found between two states of a match.
void main() {
  /// Every step of the matches in which something is shown, for one viewer.
  Iterable<(ProjectedGameState, ProjectedGameState, List<TableMoment>)> steps(
    PlayerSeat viewer,
  ) sync* {
    for (final states in momentMatches) {
      for (var i = 1; i < states.length; i++) {
        final before = projectGameState(
          states[i - 1],
          .values.byName(viewer.name),
        );
        final after = projectGameState(states[i], .values.byName(viewer.name));
        yield (before, after, momentsIn(before, after));
      }
    }
  }

  test('an effect at playing is called as on the card', () {
    final words = {
      for (final viewer in PlayerSeat.values)
        for (final (_, _, moments) in steps(viewer))
          for (final moment in moments)
            if (moment case TableMoment(moment: .effect, :final by?))
              (momentCatalog[by.cardId]!.type == .event, moment.word),
    };
    expect(words, contains((true, 'MAIN!')));
    expect(words, contains((false, 'ON PLAY!')));
    expect(words, isNot(contains((true, 'ON PLAY!'))));
  });

  test('both players see every play, block, knockout and lost Life', () {
    for (final viewer in PlayerSeat.values) {
      final seen = <CardMoment, int>{};
      for (final (before, after, moments) in steps(viewer)) {
        for (final TableMoment(:moment) in moments) {
          seen[moment] = (seen[moment] ?? 0) + 1;
        }
        // No card is in two of them, and nothing is shown twice.
        final hit = [
          for (final moment in moments)
            for (final hit in moment.hits) hit.card.instanceId,
          // A card can be played and then use its effect.
          for (final moment in moments)
            if (moment.moment != .play) ?moment.card?.instanceId,
        ];
        expect(hit.toSet(), hasLength(hit.length));
        final shown = [for (final moment in moments) ...moment.shows];
        expect(shown.toSet(), hasLength(shown.length));

        for (final seat in PlayerSeat.values) {
          final cards = {
            for (final card in after.cardsInPlay(seat)) card.instanceId,
          };
          final old = {
            for (final card in before.cardsInPlay(seat)) card.instanceId,
          };
          expect({
            for (final moment in moments)
              if (moment.moment == .play && moment.seat == seat)
                moment.card!.instanceId,
          }, cards.difference(old));
        }
        for (final entry in after.log) {
          if (entry.sequence <= before.sequence) continue;
          if (entry.type == 'characterKo') {
            for (final id in entry.targetInstanceIds) {
              // Whoever comes back at once is still in play.
              if (after.findInPlay(id) != null) continue;
              expect(
                moments.expand((moment) => moment.hits),
                contains(
                  isA<MomentHit>()
                      .having((hit) => hit.card.instanceId, 'id', id)
                      .having((hit) => hit.isKnockedOut, 'is out', isTrue),
                ),
              );
            }
          }
          if (entry.type == 'blockerDeclared') {
            expect(
              moments.where((moment) => moment.moment == .block),
              hasLength(1),
            );
          }
        }
      }
      expect(seen.keys, containsAll(CardMoment.values), reason: '$seen');
    }
  });

  test('what is plain is left to the table', () {
    for (final (before, after, all) in steps(.p1)) {
      expect(momentsIn(before, after, styleOf: (_) => .plain), isEmpty);
      for (final moment in CardMoment.values) {
        final only = momentsIn(
          before,
          after,
          styleOf: (other) => other == moment ? .quiet : .plain,
        );
        expect(
          only.map((shown) => shown.moment).toSet().difference({moment}),
          isEmpty,
        );
        if (all.length == 1 && all.single.moment == moment) {
          expect(only, hasLength(1));
        }
      }
    }
  });

  test('it is known which card did it, also of a knockout by itself', () {
    var knockOuts = 0;
    for (final viewer in PlayerSeat.values) {
      for (final (before, after, all) in steps(viewer)) {
        for (final TableMoment(:moment, :by, :card, :hits, :seat) in all) {
          if (moment == .effect) expect(by, isNotNull);
          if (moment != .effect && moment != .event) continue;
          if (!hits.any((hit) => hit.isKnockedOut)) continue;
          final alone = momentsIn(
            before,
            after,
            styleOf: (moment) => moment == .knockOut ? .power : .plain,
          ).single;
          expect(alone.by?.instanceId, (by ?? card)!.instanceId);
          expect(alone.seat, seat);
          knockOuts++;
        }
      }
    }
    expect(knockOuts, isPositive);
  });

  test('the effect of a knocked-out card is named where the card is', () {
    final seen = <bool>{};
    for (final states in momentMatches) {
      for (var i = 1; i < states.length; i++) {
        final (old, now) = (states[i - 1], states[i]);
        if (!now.log.any(
          (entry) =>
              entry.sequence > old.sequence && entry.type == 'characterKo',
        )) {
          continue;
        }
        final later = withEffectOfKnockedOut(old, now);
        final out = later.log.last.sourceInstanceId!;
        final after = projectGameState(later, .p1);
        if (after.findInPlay(out) != null) continue;
        // As it was, and as if an effect knocks it out.
        for (final start in [old, old.copyWith(clearBattle: true)]) {
          final before = projectGameState(start, .p1);
          final moments = momentsIn(before, after);
          final effect = moments
              .where((shown) => shown.moment == .effect)
              .firstOrNull;
          // An Event says all that comes of it.
          if (effect == null) {
            expect(
              moments.map((shown) => shown.moment),
              contains(CardMoment.event),
            );
            continue;
          }
          // It is either still there when its name is said, or in the trash.
          final isThere = effect.hits.any((hit) => hit.card.instanceId == out);
          seen.add(isThere);
          expect(effect.by!.instanceId, out);
          expect(effect.word, isNotEmpty);
          expect(effect.card, isNull);
          expect(
            effect.from,
            isThere ? TablePlace.card(out) : TablePlace.trash(effect.seat),
          );
          if (!isThere) {
            expect(
              moments
                  .takeWhile((shown) => shown != effect)
                  .expand((shown) => shown.hits)
                  .map((hit) => hit.card.instanceId),
              contains(out),
            );
          }
        }
      }
    }
    expect(seen, {true, false});
  });

  test('a change is told as it is, and only if a card did it', () {
    var told = 0;
    for (final viewer in PlayerSeat.values) {
      for (final (before, after, moments) in steps(viewer)) {
        final isNextTurn = before.activePlayer != after.activePlayer;
        for (final moment in moments) {
          for (final hit in moment.hits) {
            final label = hit.label;
            if (label == null) continue;
            told++;
            expect(isNextTurn, isFalse);
            final now = after.findInPlay(hit.card.instanceId)!.$2;
            if (RegExp(r'^[+−]\d+$').hasMatch(label)) {
              final gain = hit.powerAfter! - hit.power;
              expect(label, '${gain < 0 ? '−' : '+'}${gain.abs()}');
              expect(hit.isGood, gain > 0);
            } else if (label == 'Rested' || label == 'Active') {
              expect(now.rested, label == 'Rested');
              expect(hit.card.rested, isNot(now.rested));
            }
          }
        }
      }
    }
    expect(told, greaterThan(20));
  });

  test('every Counter, hit on a Leader and given Energy is shown', () {
    for (final viewer in PlayerSeat.values) {
      for (final (before, after, moments) in steps(viewer)) {
        Iterable<TableMoment> all(CardMoment moment) =>
            moments.where((shown) => shown.moment == moment);
        final news = after.log.where(
          (entry) => entry.sequence > before.sequence,
        );
        if (after.battle != null) {
          expect(
            all(.counter).map((shown) => shown.card!.instanceId),
            unorderedEquals([
              for (final entry in news)
                if (entry.type == 'counterPlayed' ||
                    entry.type == 'counterEventPlayed')
                  entry.sourceInstanceId,
            ]),
          );
        }
        if (before.battle case final battle? when after.battle == null) {
          final defender = battle.defenderSeat;
          final isLeader =
              battle.targetInstanceId ==
              before.boardOf(defender).leader.instanceId;
          final hasLess =
              after.boardOf(defender).lifeCount <
              before.boardOf(defender).lifeCount;
          if (isLeader && hasLess) expect(all(.life), hasLength(1));
        }
        if (before.activePlayer != after.activePlayer) continue;
        expect(
          {
            for (final shown in all(.energy))
              shown.hits.single.card.instanceId: shown.energy,
          },
          {
            for (final seat in PlayerSeat.values)
              for (final card in before.cardsInPlay(seat))
                if (after.findInPlay(card.instanceId)?.$2 case final now?
                    when now.attachedEnergy > card.attachedEnergy)
                  card.instanceId: now.attachedEnergy - card.attachedEnergy,
          },
        );
      }
    }
  });
}
