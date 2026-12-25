import 'dart:convert';

import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

import 'browser.dart';
import 'open_venue.dart';

const _none = EmptyPayload();

LocalizedText _text(String en) => LocalizedText({'en': en, 'sl': '$en (sl)'});

SaveTriviaQuestionRequest _question({
  String text = 'Which?',
  List<String> answers = const ['Rome', 'Paris'],
}) => SaveTriviaQuestionRequest(
  id: null,
  text: _text(text),
  answers: [for (final answer in answers) _text(answer)],
  correct: 0,
);

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  late OpenVenue venue;
  late TableCode code;
  setUp(() async {
    venue = await openVenue(postgres);
    await venue.boss.call(
      saveTable,
      const SaveTableRequest(id: null, name: '12', zone: 'Terrace'),
    );
    code = (await venue.boss.call(
      getTables,
      _none,
    )).valueOrNull!.tables.single.code;
  });

  Future<TriviaGameDto> play<T>(
    Browser who,
    Endpoint<T, TriviaStateDto> endpoint,
    T request,
  ) async => (await who.call(endpoint, request)).valueOrNull!.game!;
  Future<TriviaGameDto> start() async {
    await venue.boss.call(saveTriviaQuestion, _question());
    return await play(
      venue.waiter,
      startTrivia,
      const StartTriviaRequest(count: 1, seconds: 20),
    );
  }

  Future<TriviaGameDto> advance(TriviaGameDto from) => play(
    venue.waiter,
    advanceTrivia,
    AdvanceTriviaRequest(
      gameId: from.id,
      phase: from.phase,
      number: from.number,
    ),
  );
  AnswerTriviaRequest answer(String gameId, {int answer = 0}) =>
      AnswerTriviaRequest(
        tableCode: code,
        gameId: gameId,
        number: 1,
        answer: answer,
      );

  test('a waiter hosts a quiz, and a table wins it', () async {
    final state = await venue.guest.call(
      getTriviaState,
      const TriviaStateRequest(null),
    );
    expect(state.valueOrNull, const TriviaStateDto(null));

    final lobby = await start();
    expect(lobby.phase, TriviaPhase.lobby);
    final joined = await play(venue.guest, joinTrivia, JoinTriviaRequest(code));
    expect((joined.teams, joined.mine != null), (1, true));

    final asked = await advance(lobby);
    expect(asked.question!.correct, 0);
    final open = await play(
      venue.guest,
      getTriviaState,
      TriviaStateRequest(code),
    );
    expect(open.question!.text, _text('Which?'));
    expect(open.question!.correct, isNull);
    final answered = await play(venue.guest, answerTrivia, answer(lobby.id));
    expect(answered.mine!.answer, 0);
    expect(answered.mine!.points, isNull);

    // The host's second tap shows where the quiz is now, and skips nothing.
    final reveal = await advance(asked);
    expect(await advance(asked), reveal);
    expect(reveal.phase, TriviaPhase.reveal);
    final late = await venue.guest.call(
      answerTrivia,
      answer('00000000-0000-0000-0000-000000000000'),
    );
    expect(late.errorOrNull?.code, ApiErrorCode.conflict);

    final end = await advance(reveal);
    expect(end.phase, TriviaPhase.finished);
    final won = await play(
      venue.guest,
      getTriviaState,
      TriviaStateRequest(code),
    );
    expect(
      won.mine!.score!.table,
      const GuestTableDto(name: '12', zone: 'Terrace'),
    );
    expect(won.mine!.score!.place, 1);
  });

  test("the host's screen hears of every change, but not of others", () async {
    var changes = 0;
    final trivia = TriviaService(
      venue.database.triviaQuestions,
      venue.database.triviaGames,
      onChanged: () => changes++,
    );
    Future<void> expectChanges(
      int count,
      Future<Object?> Function() run,
    ) async {
      changes = 0;
      await run();
      expect(changes, count);
    }

    await trivia.saveQuestion(_question());
    const request = StartTriviaRequest(count: 1, seconds: 20);
    await expectChanges(1, () => trivia.start(request));
    await expectChanges(0, () => trivia.start(request));
    final lobby = (await trivia.forStaff()).game!;
    await expectChanges(0, () => trivia.answer(answer(lobby.id)));
    expect((await trivia.forStaff()).game!.teams, 0);
    await expectChanges(1, () => trivia.join(JoinTriviaRequest(code)));
    await expectChanges(0, () => trivia.join(JoinTriviaRequest(code)));
    final id = (await trivia.forStaff()).game!.id;
    final move = AdvanceTriviaRequest(gameId: id, phase: .lobby, number: 0);
    await expectChanges(1, () => trivia.advance(move));
    await expectChanges(0, () => trivia.advance(move));
    await expectChanges(1, () => trivia.answer(answer(id)));
    await expectChanges(0, () => trivia.answer(answer(id, answer: 1)));
    final gone = AnswerTriviaRequest(
      tableCode: .random(),
      gameId: id,
      number: 1,
      answer: 0,
    );
    await expectChanges(0, () => trivia.answer(gone));
    await expectChanges(1, () => trivia.end(EndTriviaRequest(id)));
    await expectChanges(0, () => trivia.end(EndTriviaRequest(id)));
  });

  test('and it hears of them over the live connection', () async {
    final socket = await venue.waiter.listen();
    final types = socket.map(
      (text) => (jsonDecode(text as String) as Map<String, Object?>)['type'],
    );
    final heard = expectLater(types, emitsThrough(triviaChangedEvent));
    await start();
    await heard;
    await socket.close();
  });

  test('admins write the questions, and guests see none of them', () async {
    final id = (await start()).id;
    final all = await venue.waiter.call(getTriviaQuestions, _none);
    final question = all.valueOrNull!.questions.single;
    expect(question.text, _text('Which?'));
    for (final (request, waiter)
        in <(Future<ApiResult<Object?>> Function(Browser), ApiErrorCode?)>[
          ((who) => who.call(saveTriviaQuestion, _question()), .forbidden),
          (
            (who) => who.call(
              deleteTriviaQuestion,
              TriviaQuestionIdRequest(question.id),
            ),
            .forbidden,
          ),
          ((who) => who.call(getTriviaQuestions, _none), null),
          ((who) => who.call(getTriviaGame, _none), null),
          (
            (who) => who.call(
              startTrivia,
              const StartTriviaRequest(count: 1, seconds: 20),
            ),
            .conflict,
          ),
          (
            (who) => who.call(
              advanceTrivia,
              AdvanceTriviaRequest(gameId: id, phase: .reveal, number: 1),
            ),
            null,
          ),
          ((who) => who.call(endTrivia, EndTriviaRequest(id)), null),
        ]) {
      expect(
        (await request(venue.guest)).errorOrNull?.code,
        ApiErrorCode.unauthorized,
      );
      expect((await request(venue.waiter)).errorOrNull?.code, waiter);
    }
    final gone = await venue.boss.call(
      deleteTriviaQuestion,
      TriviaQuestionIdRequest(question.id),
    );
    expect(gone.isOk, isTrue);
  });

  test('refuses bad input', () async {
    for (final (bad, fields) in [
      (_question(text: 'x' * 301), ['text']),
      (_question(answers: const ['Rome', 'rome']), ['answers']),
      (_question(answers: const ['Rome']), ['answers']),
      (
        _question(text: 'a\u0000', answers: const ['Rome', '\ud800']),
        ['text', 'answers'],
      ),
    ]) {
      final result = await venue.boss.call(saveTriviaQuestion, bad);
      expect(result.errorOrNull?.code, ApiErrorCode.validationFailed);
      expect(result.errorOrNull!.fieldErrors.keys, fields);
    }
    for (final (count, seconds, field) in [
      (0, 20, 'count'),
      (51, 20, 'count'),
      (1, 7, 'seconds'),
    ]) {
      final result = await venue.waiter.call(
        startTrivia,
        StartTriviaRequest(count: count, seconds: seconds),
      );
      expect(result.errorOrNull?.fieldErrors, {field: 'invalid'});
    }
  });

  test('one table cannot flood the quiz', () async {
    await start();
    final results = [
      for (var i = 0; i < 61; i++)
        await venue.guest.call(joinTrivia, JoinTriviaRequest(code)),
    ];
    expect(results[59].isOk, isTrue);
    expect(results.last.errorOrNull?.code, ApiErrorCode.rateLimited);
    // It can still look.
    final seen = await venue.guest.call(
      getTriviaState,
      TriviaStateRequest(code),
    );
    expect(seen.valueOrNull!.game!.teams, 1);
  });

  test('a venue without a quiz has none of this', () async {
    final other = await openVenue(postgres, hasTrivia: false);
    for (final endpoint in [getTriviaGame.path, getTriviaQuestions.path]) {
      expect((await other.boss.download(endpoint)).status, 404);
    }
    for (final (browser, isOn) in [(other.guest, false), (venue.guest, true)]) {
      final bootstrap = await browser.call(getVenueBootstrap, _none);
      expect(bootstrap.valueOrNull!.capabilities.triviaEnabled, isOn);
    }
  });
}
