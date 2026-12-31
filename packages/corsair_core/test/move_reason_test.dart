import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);
  final decks = [for (final color in CardColor.values) buildStarterDeck(color)];

  /// Each moment in which somebody chooses, in matches between two bots.
  Iterable<(GameState, PlayerSeat, List<GameAction>)> moments() sync* {
    for (var seed = 1; seed <= 8; seed++) {
      var state = engine
          .createMatch(
            matchId: 'm',
            p1Deck: decks[seed % decks.length],
            p2Deck: decks[(seed + 1) % decks.length],
            seed: seed,
          )
          .valueOrNull!;
      for (var i = 0; i < 400 && !state.isGameOver; i++) {
        final seat = state.waitsFor!;
        yield (state, seat, engine.legalActions(state, seat));
        state = engine
            .applyAction(
              state,
              seat,
              SoloBot(catalog).chooseAction(state, seat),
            )
            .valueOrNull!;
      }
    }
  }

  /// [state] after [action], once nobody defends any more. `null` if something
  /// else is asked on the way.
  GameState? settled(GameState state, PlayerSeat seat, GameAction action) {
    var next = engine.applyAction(state, seat, action).valueOrNull!;
    while (next.battle != null) {
      if (next.pendingPrompt != null || next.waitsFor == null) return null;
      final pass = engine
          .legalActions(next, next.waitsFor!)
          .where(
            (action) =>
                action is PassCounterStepAction ||
                action is DeclareBlockerAction &&
                    action.blockerInstanceId == null,
          )
          .firstOrNull;
      if (pass == null) return null;
      next = engine.applyAction(next, next.waitsFor!, pass).valueOrNull!;
    }
    return next.pendingPrompt == null ? next : null;
  }

  int? number(RegExp what, String text) => switch (what.firstMatch(text)) {
    final match? => int.parse(match[1]!),
    _ => null,
  };

  test('what it says about a battle is what happens', () {
    final checked = <String, int>{};
    void check(String what, Object? actual, Object? expected, String why) {
      expect(actual, expected, reason: '$what: $why');
      checked.update(what, (count) => count + 1, ifAbsent: () => 1);
    }

    for (final (state, seat, legal) in moments()) {
      for (final action in legal) {
        final why = reasonFor(catalog, state, action, seat);
        if (why == null) continue;
        final other = seat.opponent;
        if (action is DeclareAttackAction) {
          final after = settled(state, seat, action);
          if (after == null) continue;
          if (why.contains('hit wins')) {
            check('wins', after.winner, seat, why);
          } else if (number(RegExp(r'takes (\d+)'), why) case final hits?) {
            check(
              'hits',
              state.boardOf(other).life.length -
                  after.boardOf(other).life.length,
              hits,
              why,
            );
          }
        } else if (action is PlayCounterCardAction ||
            action is PassCounterStepAction) {
          final after = settled(state, seat, action);
          if (after == null) continue;
          final lost =
              state.boardOf(seat).life.length - after.boardOf(seat).life.length;
          if (why.contains('fails')) {
            check('fails', lost, 0, why);
            check('goes on', after.isGameOver, isFalse, why);
          } else if (number(RegExp(r'still have (\d+)'), why)
              case final left?) {
            check('left', after.boardOf(seat).life.length, left, why);
          }
        } else if (action is AttachEnergyAction) {
          final after = settled(state, seat, action)!;
          final (_, card) = after.findInPlay(action.targetInstanceId)!;
          final power = after.effectivePower(seat, card, catalog);
          if (number(RegExp(r'(\d+) power'), why) case final said?) {
            check('power', power, said, why);
          }
          if (why.contains('reaches')) {
            final leader = after.effectivePower(
              other,
              after.boardOf(other).leader,
              catalog,
            );
            check('reaches', power >= leader, isTrue, why);
          }
        } else if (action is PlayCardAction) {
          final cost = number(RegExp(r'costs (\d+)'), why)!;
          final now = engine.applyAction(state, seat, action).valueOrNull!;
          // What it does right away can give or take Energy, too.
          if (now.pendingPrompt == null && !why.contains('right when')) {
            check(
              'price',
              now.boardOf(seat).activeEnergy <=
                  state.boardOf(seat).activeEnergy - cost,
              isTrue,
              why,
            );
          }
        }
      }
    }
    for (final what in const [
      'wins',
      'hits',
      'fails',
      'left',
      'power',
      'reaches',
      'price',
    ]) {
      expect(checked[what] ?? 0, greaterThan(5), reason: '$what: $checked');
    }
  });

  test('it depends on nothing that the player does not see', () {
    var compared = 0;
    for (final (state, seat, legal) in moments().take(300)) {
      final board = state.boardOf(seat.opponent);
      List<CardInstance> others(List<CardInstance> place) => [
        for (final card in place)
          if (card.faceUp)
            card
          else
            CardInstance(
              instanceId: card.instanceId,
              cardId: board.leader.cardId,
            ),
      ];
      final guess = state.withBoard(
        seat.opponent,
        board.copyWith(
          hand: others(board.hand),
          deck: others(board.deck),
          life: others(board.life),
        ),
      );
      for (final action in legal) {
        final why = reasonFor(catalog, state, action, seat);
        expect(reasonFor(catalog, guess, action, seat), why);
        if (why != null) compared++;
      }
    }
    expect(compared, greaterThan(100));
  });

  test('says each kind of thing in the words of the cards', () {
    final said = {
      for (final (state, seat, legal) in moments())
        for (final action in legal)
          ?reasonFor(
            catalog,
            state,
            action,
            seat,
          )?.replaceAll(RegExp(r'\d+'), '#'),
    };
    for (final part in const [
      'for the first turns',
      'they need +# to stop it at their Leader',
      'of your # Energy and can attack from your next turn on.',
      'can block attacks for you',
      'You still need +#.',
      'so the attack already fails',
      'what you lose goes to your hand',
      'keep the cards in your hand',
      'so it goes to the Trash',
      'instead',
    ]) {
      expect(said.any((why) => why.contains(part)), isTrue, reason: part);
    }
    // It has to fit beside the move.
    for (final why in said) {
      expect(why.length, lessThan(130), reason: why);
    }
  });

  test('knows what a battle can not beat, also only for some cards', () {
    GameState guarded(GameState state, String id, {TargetFilter? against}) =>
        state.copyWith(
          keywordModifiers: [
            KeywordModifier(
              targetInstanceId: id,
              keyword: .battleProof,
              duration: .thisTurn,
              sourceSeat: .p1,
              against: against,
            ),
          ],
        );
    const all = TargetFilter(owner: .any, zone: .field);
    var (attacks, passes, blocks) = (0, 0, 0);
    for (final (state, seat, legal) in moments()) {
      String? why(GameState state, GameAction action) =>
          reasonFor(catalog, state, action, seat);
      for (final action in legal) {
        switch (action) {
          case DeclareAttackAction(targetInstanceId: final id)
              when why(state, action)?.contains('goes to the Trash') ?? false:
            attacks++;
            expect(why(guarded(state, id), action), isNull);
            expect(why(guarded(state, id, against: all), action), isNull);
          case PassCounterStepAction()
              when why(state, action)?.contains('lose this one') ?? false:
            passes++;
            final id = state.battle!.targetInstanceId;
            for (final against in [null, all]) {
              expect(
                why(guarded(state, id, against: against), action),
                contains('can not beat it'),
              );
            }
          case DeclareBlockerAction(blockerInstanceId: final id?)
              when why(state, action)?.contains('is lost') ?? false:
            blocks++;
            for (final against in [null, all]) {
              expect(
                why(guarded(state, id, against: against), action),
                contains('can not beat it'),
              );
            }
          default:
        }
      }
    }
    expect([attacks, passes, blocks], everyElement(greaterThan(0)));
  });

  test('says nothing for a move that the numbers speak against', () {
    var hands = 0;
    for (final (state, seat, legal) in moments()) {
      if (state.pendingPrompt is MulliganPrompt) {
        hands++;
        expect([
          for (final keeps in [true, false])
            ?reasonFor(catalog, state, MulliganAction(keepHand: keeps), seat),
        ], hasLength(1));
      }
      if (legal.contains(const EndMainPhaseAction())) {
        expect(
          reasonFor(catalog, state, const EndMainPhaseAction(), seat),
          anyOf(isNull, contains('Blocker stays'), contains('defends you')),
        );
      }
    }
    expect(hands, greaterThan(5));
  });

  test('speaks of their Leader only for one that can attack it', () {
    var compared = 0;
    for (final (state, seat, legal) in moments()) {
      for (final action in legal.whereType<AttachEnergyAction>()) {
        final id = action.targetInstanceId;
        final why = reasonFor(catalog, state, action, seat);
        if (why == null || !why.contains('their Leader')) continue;
        final board = state.boardOf(seat);
        final card = state.findInPlay(id)!.$2;
        if (card == board.leader || state.hasKeyword(card, .rush, catalog)) {
          continue;
        }
        // As if it had come in this turn, and may only attack Characters.
        final fresh = state
            .withBoard(
              seat,
              board.copyWith(
                characters: [
                  for (final card in board.characters)
                    if (card.instanceId == id)
                      card.copyWith(turnPlayed: state.turnNumber)
                    else
                      card,
                ],
              ),
            )
            .copyWith(
              keywordModifiers: [
                KeywordModifier(
                  targetInstanceId: id,
                  keyword: .rushCharacters,
                  duration: .thisTurn,
                  sourceSeat: seat,
                ),
              ],
            );
        compared++;
        expect(
          reasonFor(catalog, fresh, action, seat),
          contains('for this turn'),
        );
      }
    }
    expect(compared, greaterThan(5));
  });

  test('the coach gives its reasons, and they survive the way to the app', () {
    final coach = MatchCoach(catalog);
    var reasons = 0;
    for (final (state, seat, _) in moments().take(24)) {
      final advice = coach.advise(state, seat);
      if (advice == null) continue;
      for (final idea in advice.ideas) {
        expect(idea.why, reasonFor(catalog, state, idea.action, seat));
        expect(CoachIdea.fromJson(idea.toJson()), idea);
        if (idea.why != null) reasons++;
      }
    }
    expect(reasons, greaterThan(5));
    // As an older server says it.
    expect(
      CoachIdea.fromJson(
        const CoachIdea(action: EndMainPhaseAction(), move: 'end').toJson(),
      ).why,
      isNull,
    );
  });
}
