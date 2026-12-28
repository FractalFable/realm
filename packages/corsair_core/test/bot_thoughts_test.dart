import 'dart:convert';

import 'package:corsair_core/corsair_core.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final engine = GameEngine(catalog);

  /// Some decisions of a match between two planning bots.
  final decisions = () {
    const effort = PlanningEffort(guesses: 2, moves: 7);
    final bot = SoloBot(catalog, difficulty: .planning, effort: effort);
    var state = engine
        .createMatch(
          matchId: 'm',
          p1Deck: buildStarterDeck(.red),
          p2Deck: buildEx02StarterDeck(),
          seed: 5,
        )
        .valueOrNull!;
    final found = <(GameState, PlannedMove)>[];
    while (!state.isGameOver && found.length < 120) {
      final seat = engine.legalActions(state, .p1).isNotEmpty
          ? PlayerSeat.p1
          : PlayerSeat.p2;
      final planned = bot.decide(state, seat);
      found.add((state, planned));
      state = engine.applyAction(state, seat, planned.action).valueOrNull!;
    }
    return found;
  }();

  test('is the same bot as without the reasons', () {
    const effort = PlanningEffort(guesses: 2, moves: 7);
    final bot = SoloBot(catalog, difficulty: .planning, effort: effort);
    for (final (state, planned) in decisions.take(30)) {
      final seat = engine.legalActions(state, .p1).isNotEmpty
          ? PlayerSeat.p1
          : PlayerSeat.p2;
      expect(bot.chooseAction(state, seat).toJson(), planned.action.toJson());
    }
  });

  test('gives a chance for each move that was compared', () {
    final reasons = {for (final (_, planned) in decisions) planned.why};
    expect(reasons, containsAll([MoveReason.onlyMove, MoveReason.compared]));
    for (final (_, planned) in decisions) {
      if (planned.why == .compared || planned.why == .quieter) {
        expect(planned.chances, hasLength(planned.moves.length));
        expect(planned.chances, everyElement(inInclusiveRange(0, 1)));
      }
    }
  });

  test('names the moves with their cards, and keeps them in JSON', () {
    var named = 0;
    for (final (state, planned) in decisions) {
      final thoughts = BotThoughts.of(catalog, state, planned);
      if (thoughts == null) {
        expect(planned.action, isA<ChooseTurnOrderAction>());
        continue;
      }
      expect(thoughts.moves.length, lessThanOrEqualTo(5));
      for (final ConsideredMove(:move) in thoughts.moves) {
        // Only an ID, for a card that was not found.
        expect(move, isNot(matches(RegExp(r'(^|, |to |with |play )\['))));
        named += move.contains(RegExp(r'\([A-Z0-9]+-\d+\) \[')) ? 1 : 0;
      }
      final json = jsonDecode(jsonEncode(thoughts.toJson()));
      final read = BotThoughts.fromJson(json as Map<String, Object?>);
      expect(read.toJson(), thoughts.toJson());
      expect(read.lines, thoughts.lines);
    }
    expect(named, greaterThan(20));
  });

  test('a quieter move is not said to be better than it was', () {
    final (state, _) = decisions.last;
    final thoughts = BotThoughts.of(
      catalog,
      state,
      const PlannedMove(
        [EndMainPhaseAction(), ConcedeAction()],
        [15, 15],
        chances: [.58, .6],
        why: .quieter,
        ownScore: 14.6,
      ),
    )!;
    expect([for (final move in thoughts.moves) move.score], [14.6, 15]);
    final styled = BotThoughts.of(
      catalog,
      state,
      const PlannedMove(
        [EndMainPhaseAction(), ConcedeAction()],
        [15, 15],
        why: .style,
        ownScore: 12,
      ),
    )!;
    expect([for (final move in styled.moves) move.score], [12, 15]);
    expect(styled.lines.first, contains('fits its style'));
    for (final (_, planned) in decisions) {
      expect(planned.ownScore, planned.why == .quieter ? isNotNull : isNull);
      if (planned.ownScore case final own?) {
        expect(own, lessThanOrEqualTo(planned.scores.first));
        // Nor does it give up a chance to win for it.
        expect(planned.chances.first, greaterThan(planned.chances[1] - .021));
      }
    }
  });

  test('a bot that follows rules has none', () {
    final (state, _) = decisions.first;
    final seat = engine.legalActions(state, .p1).isNotEmpty
        ? PlayerSeat.p1
        : PlayerSeat.p2;
    final planned = SoloBot(catalog).decide(state, seat);
    expect(planned.why, MoveReason.rules);
    expect(BotThoughts.of(catalog, state, planned), isNull);
  });

  test('a card pack can say where it comes from', () {
    final json = {
      ...buildStarterPackManifest().toJson(),
      'revision': 'abc, 2026-01-02',
    };
    final pack = CardPackManifest.parse(jsonEncode(json));
    expect(pack.toJson()['revision'], 'abc, 2026-01-02');
    final versions = MatchVersions.of(CardCatalog.fromManifest(pack), app: 'x');
    expect(versions.packRevision, 'abc, 2026-01-02');
    expect(
      versions.line,
      'App x, cards ${pack.packId} ${pack.version} (abc, 2026-01-02)',
    );
  });
}
