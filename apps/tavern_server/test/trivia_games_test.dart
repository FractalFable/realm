import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:realm_server_kit/realm_server_kit.dart';
import 'package:realm_server_kit/testing.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';
import 'package:tavern_server/tavern_server.dart';
import 'package:test/test.dart';

LocalizedText _text(String en) => LocalizedText({'en': en, 'sl': '$en (sl)'});

SaveTriviaQuestionRequest _question(String text, {String? id}) =>
    SaveTriviaQuestionRequest(
      id: id,
      text: _text(text),
      answers: [_text('No'), _text('Yes "1"'), _text('Maybe')],
      correct: 1,
    );

void main() {
  late TestPostgres postgres;
  setUpAll(() async => postgres = await TestPostgres.start());
  tearDownAll(() => postgres.stop());

  Future<TavernDatabase> open(String url) async => (await TavernDatabase.open(
    {'DATABASE_URL': url},
    defaultMigrations: Directory('migrations'),
    defaultAuthMigrations: Directory('../../packages/realm_auth/migrations'),
  ))!;

  late TriviaQuestionRepository questions;
  late TriviaGameRepository games;
  late Pool<void> pool;
  setUp(() async {
    final url = postgres.url(await postgres.createDatabase());
    final database = await open(url);
    questions = database.triviaQuestions;
    games = database.triviaGames;
    pool = openDatabase(url);
    addTearDown(() async {
      await pool.close();
      await database.close();
    });
    await pool.execute(
      "INSERT INTO venue_tables (name, code) VALUES ('1', 'code-of-table-1'), "
      "('2', 'code-of-table-2'), ('10', 'code-of-table-10')",
    );
  });

  final one = TableCode(value: 'code-of-table-1');
  final two = TableCode(value: 'code-of-table-2');
  final ten = TableCode(value: 'code-of-table-10');

  Future<void> addQuestions(int count) async {
    for (var i = 1; i <= count; i++) {
      expect((await questions.save(_question('Is it $i?'))).isOk, isTrue);
    }
  }

  Future<void> start({int count = 2}) async => expect(
    (await games.start(count: count, seconds: 20)).errorOrNull,
    isNull,
  );
  Future<TriviaGameDto> staff() async => (await games.loadForStaff()).game!;
  Future<TriviaGameDto> guest([TableCode? code]) async =>
      (await games.loadForGuests(code)).game!;
  Future<void> advance() async {
    final now = await staff();
    expect(
      await games.advance(now.id, phase: now.phase, number: now.number),
      isTrue,
    );
  }

  Future<void> wait(num seconds) => pool.execute(
    "UPDATE trivia_games SET phase_at = phase_at - interval '$seconds s'",
  );
  Future<ApiResult<bool>> answer(
    TableCode code,
    int answer, {
    int number = 1,
    String? gameId,
  }) async => await games.answer(
    AnswerTriviaRequest(
      tableCode: code,
      gameId: gameId ?? (await staff()).id,
      number: number,
      answer: answer,
    ),
  );
  void expectCode(ApiResult<Object?> result, ApiErrorCode code) =>
      expect(result.errorOrNull?.code, code);

  test('a quiz goes from the lobby to the winner', () async {
    expect((await games.loadForStaff()).game, isNull);
    await addQuestions(2);
    await start();
    expect((await games.join(ten)).valueOrNull, isTrue);
    expect((await games.join(ten)).valueOrNull, isFalse);
    await games.join(two);

    var seen = await guest(ten);
    expect((seen.phase, seen.number, seen.count), (TriviaPhase.lobby, 0, 2));
    expect((seen.question, seen.teams), (null, 2));
    expect(seen.scores, isEmpty);
    expect(
      seen.mine,
      const MyTriviaDto(answer: null, points: null, score: null),
    );
    expect((await guest()).mine, isNull);
    // The staff see who plays, table 2 before table 10.
    expect((await staff()).scores.map((s) => s.table.name), ['2', '10']);

    await advance();
    expect((await answer(ten, 1)).valueOrNull, isTrue);
    // Table 1 did not join before.
    expect((await answer(one, 0)).valueOrNull, isTrue);
    seen = await guest(ten);
    expect((seen.phase, seen.number), (TriviaPhase.question, 1));
    expect((seen.teams, seen.answered), (3, 2));
    expect(seen.question!.limit, const Duration(seconds: 20));
    expect(seen.question!.left.inSeconds, inInclusiveRange(15, 20));

    await advance();
    seen = await guest(ten);
    expect(seen.phase, TriviaPhase.reveal);
    expect(seen.question!.correct, 1);
    expect(seen.question!.picks, [1, 1, 0]);
    final points = seen.mine!.points!;
    expect(points, inInclusiveRange(90, 100));
    expect(seen.scores.map((s) => (s.place, s.table.name, s.points)), [
      (1, '10', points),
      (2, '1', 0),
      (2, '2', 0),
    ]);
    expect(seen.mine!.score, seen.scores.first);

    await advance();
    seen = await guest(ten);
    expect((seen.phase, seen.number), (TriviaPhase.question, 2));
    expect((seen.answered, seen.mine!.answer), (0, null));
    await wait(10);
    await answer(two, 1, number: 2);
    await advance();
    await advance();
    seen = await guest(two);
    expect((seen.phase, seen.question), (TriviaPhase.finished, null));
    expect(seen.scores.map((s) => s.table.name), ['10', '2', '1']);
    expect(seen.mine!.score!.place, 2);
    expect(seen.mine!.score!.points, inInclusiveRange(70, 75));
    expect(await games.advance(seen.id, phase: .finished, number: 2), isFalse);
  });

  test('guests cannot find out the answer before it is shown', () async {
    await addQuestions(1);
    await start(count: 1);
    await advance();
    await answer(one, 1);
    for (final code in [null, one, two]) {
      final seen = await guest(code);
      expect(seen.question!.correct, isNull);
      expect(seen.question!.picks, isEmpty);
      expect(seen.scores, isEmpty);
      expect((seen.mine?.points, seen.mine?.score), (null, null));
    }
    expect((await guest(one)).mine!.answer, 1);
    final host = await staff();
    expect(host.question!.correct, 1);
    expect(host.question!.picks, [0, 1, 0]);
    expect(host.scores.single.points, greaterThan(0));
  });

  test('the first answer counts, if it is in time', () async {
    await addQuestions(2);
    await start();
    expectCode(await answer(one, 1), .conflict); // Still in the lobby.
    await advance();
    for (final wrong in [-1, 3]) {
      expectCode(await answer(one, wrong), .validationFailed);
    }
    expect((await staff()).teams, 0); // Those do not play.
    final both = await [answer(one, 0), answer(one, 1)].wait;
    expect(both.map((r) => r.valueOrNull), unorderedEquals([true, false]));

    await wait(21);
    expect((await answer(two, 1)).valueOrNull, isTrue); // A slow phone.
    await wait(2);
    expectCode(await answer(ten, 1), .conflict);
    // Sending it again is fine, also when it is late.
    expect((await answer(two, 0)).valueOrNull, isFalse);
    await advance();
    expect((await guest(two)).mine!.points, 50);
    expectCode(await answer(ten, 1), .conflict);

    await advance();
    expectCode(await answer(ten, 1), .conflict); // To the first question.
    for (final id in ['x', '00000000-0000-0000-0000-000000000000']) {
      expectCode(await answer(ten, 1, number: 2, gameId: id), .conflict);
    }
    final unknown = TableCode(value: 'no-such-table-code');
    expectCode(await answer(unknown, 1, number: 2), .notFound);
    expectCode(await games.join(unknown), .notFound);
  });

  test('two hosts, or a double tap, skip nothing', () async {
    await addQuestions(2);
    await start();
    final before = await staff();
    final moves = await [
      for (var i = 0; i < 3; i++)
        games.advance(before.id, phase: .lobby, number: 0),
    ].wait;
    expect(moves.where((moved) => moved), hasLength(1));
    expect((await staff()).number, 1);
    expect(
      await games.advance(before.id, phase: .question, number: 2),
      isFalse,
    );
    expect(await games.advance('x', phase: .question, number: 1), isFalse);
  });

  test('there is one quiz, and only with enough questions', () async {
    await addQuestions(2);
    expectCode(await games.start(count: 3, seconds: 20), .conflict);
    expect((await games.loadForStaff()).game, isNull);
    final results = await [
      for (var i = 0; i < 3; i++) games.start(count: 2, seconds: 20),
    ].wait;
    expect(results.where((r) => r.isOk), hasLength(1));
    expect(
      results.map((r) => r.errorOrNull?.fieldErrors).nonNulls,
      everyElement({'game': 'taken'}),
    );
  });

  test('ending it shows the winner, or nothing from the lobby', () async {
    await addQuestions(2);
    await start();
    await games.join(one);
    expect(await games.end((await staff()).id), isTrue);
    expect((await games.loadForStaff()).game, isNull);

    await start();
    await advance();
    await answer(one, 1);
    final id = (await staff()).id;
    expect(await games.end(id), isTrue);
    expect(await games.end(id), isFalse);
    expect(await games.end('x'), isFalse);
    expect((await guest(one)).mine!.score!.place, 1);
    expect((await games.join(two)).valueOrNull, isFalse);

    // The next one replaces it.
    await start();
    expect((await staff()).phase, TriviaPhase.lobby);
    expect(
      (await pool.execute('SELECT count(*) FROM trivia_games')).single.single,
      1,
    );
  });

  test('does not stay on the screens of guests for ever', () async {
    await addQuestions(1);
    await start(count: 1);
    await wait(6 * 3600);
    expect((await games.loadForGuests(one)).game, isNull);
    expect(await staff(), isNotNull); // Who can still end it.
    await advance();
    expect(await guest(), isNotNull);
    await games.end((await staff()).id);
    await wait(29 * 60);
    expect(await guest(), isNotNull);
    await wait(60);
    expect((await games.loadForGuests(one)).game, isNull);
    expect((await games.loadForStaff()).game, isNull);
  });

  test('asks first what was not asked for the longest time', () async {
    await addQuestions(4);
    Future<String> ask() async {
      await start(count: 1);
      await advance();
      final asked = await staff();
      await games.end(asked.id);
      return asked.question!.text.resolve('en');
    }

    final asked = [for (var i = 0; i < 4; i++) await ask()];
    expect(asked.toSet(), hasLength(4));
    await pool.execute(
      Sql.named(
        "UPDATE trivia_questions SET last_asked_at = now() - interval '2 days' "
        "WHERE question ->> 'en' = @text",
      ),
      parameters: {'text': asked[1]},
    );
    expect(await ask(), asked[1]);
  });

  test('a quiz keeps its questions when admins change theirs', () async {
    await addQuestions(1);
    await start(count: 1);
    final id = (await questions.load()).questions.single.id;
    await questions.save(_question('Changed?', id: id));
    await advance();
    expect((await staff()).question!.text, _text('Is it 1?'));
    await questions.delete(id);
    expect((await staff()).question!.text, _text('Is it 1?'));
    await advance();
    expect((await staff()).phase, TriviaPhase.reveal);
  });

  test('a table that admins delete leaves the quiz', () async {
    await addQuestions(1);
    await start(count: 1);
    await advance();
    await answer(one, 1);
    await answer(two, 0);
    await pool.execute("DELETE FROM venue_tables WHERE name = '1'");
    final seen = await staff();
    expect((seen.teams, seen.answered), (1, 1));
  });

  test('nothing breaks when a table goes while it plays', () async {
    await addQuestions(1);
    for (var i = 0; i < 20; i++) {
      final code = TableCode(value: 'code-of-new-table-$i');
      await pool.execute(
        'INSERT INTO venue_tables (name, code) '
        "VALUES ('new $i', '${code.value}')",
      );
      await start(count: 1);
      final id = (await staff()).id;
      if (i.isEven) {
        await advance();
      }
      final results = await [
        games.join(code),
        for (var phone = 0; phone < 3; phone++) answer(code, 1, gameId: id),
        pool
            .execute("DELETE FROM venue_tables WHERE name = 'new $i'")
            .then((_) => const Ok<bool, ApiError>(true)),
        if (i % 4 < 2) games.end(id).then(Ok<bool, ApiError>.new),
      ].wait;
      for (final error in results.map((r) => r.errorOrNull).nonNulls) {
        expect(
          error.code,
          isIn([ApiErrorCode.notFound, ApiErrorCode.conflict]),
        );
      }
      await games.end(id);
    }
  });

  test('many phones that ask at once each see their own table', () async {
    await addQuestions(1);
    await games.start(count: 1, seconds: 20);
    await games.join(one);
    await games.join(two);
    final id = (await games.loadForStaff()).game!.id;
    await games.advance(id, phase: .lobby, number: 0);

    // The others keep asking, so there is always something being read.
    var isOver = false;
    Future<void> keepAsking() async {
      while (!isOver) {
        expect((await games.loadForGuests(ten)).game!.mine, isNull);
      }
    }

    final others = [for (var i = 0; i < 5; i++) keepAsking()];
    try {
      for (final (code, choice) in [(one, 2), (two, 1)]) {
        final before = (await games.loadForGuests(code)).game!;
        expect(before.mine!.answer, isNull);
        final sent = await games.answer(
          AnswerTriviaRequest(
            tableCode: code,
            gameId: id,
            number: 1,
            answer: choice,
          ),
        );
        expect(sent.valueOrNull, isTrue);
        // It is there at once, whatever the others were just waiting for.
        expect((await games.loadForGuests(code)).game!.mine!.answer, choice);
      }
      final [first, second, all] = await Future.wait([
        games.loadForGuests(one),
        games.loadForGuests(two),
        games.loadForGuests(null),
      ]);
      expect(first.game!.mine!.answer, 2);
      expect(second.game!.mine!.answer, 1);
      expect(all.game!.mine, isNull);
      expect([first, second, all].map((s) => s.game!.answered), [2, 2, 2]);
    } finally {
      isOver = true;
      await others.wait;
    }
  });
}
