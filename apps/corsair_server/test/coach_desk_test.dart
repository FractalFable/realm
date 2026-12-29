import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_server/src/live/coach_desk.dart';
import 'package:test/test.dart';

void main() {
  final catalog = buildDefaultCorsairCatalog();
  final state = GameEngine(catalog)
      .createMatch(
        matchId: 'm',
        p1Deck: buildStarterDeck(.red),
        p2Deck: buildStarterDeck(.blue),
        seed: 5,
      )
      .valueOrNull!;
  final seat = state.waitsFor!;

  CoachDesk open({Duration patience = const Duration(seconds: 10)}) {
    final desk = CoachDesk(catalog, patience: patience);
    addTearDown(desk.close);
    return desk;
  }

  test('answers all questions, as the bot does without an isolate', () async {
    final desk = open();
    final here = MatchCoach(catalog).advise(state, seat, guessesDeck: true);
    final answers = await Future.wait([
      desk.advise(state, seat, isWanted: () => true),
      // It is not their choice.
      desk.advise(state, seat.opponent, isWanted: () => true),
      desk.advise(state, seat, isWanted: () => true),
    ]);
    expect(answers.first!.toJson(), here!.toJson());
    expect(answers[1], isNull);
    expect(answers.last!.toJson(), here.toJson());
  });

  test('leaves out a question that nobody waits for', () async {
    final desk = open();
    await expectLater(
      desk.advise(state, seat, isWanted: () => false),
      throwsStateError,
    );
    expect(await desk.advise(state, seat, isWanted: () => true), isNotNull);
  });

  test('gives up on an answer that takes too long, and starts again', () async {
    final desk = open(patience: Duration.zero);
    for (var i = 0; i < 2; i++) {
      await expectLater(
        desk.advise(state, seat, isWanted: () => true),
        throwsStateError,
      );
    }
  });

  test('fails what is still open when it closes', () async {
    final desk = CoachDesk(catalog);
    final open = [
      for (var i = 0; i < 2; i++)
        expectLater(
          desk.advise(state, seat, isWanted: () => true),
          throwsStateError,
        ),
    ];
    desk.close();
    await Future.wait(open);
    expect(
      () => desk.advise(state, seat, isWanted: () => true),
      throwsStateError,
    );
  });
}
