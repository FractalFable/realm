import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../db/uuid.dart';
import 'trivia_question_repository.dart';

/// Keeps the quiz in Postgres, whose clock says how fast an answer was.
class TriviaGameRepository(final Pool<void> _database) {
  /// Answers that come this much too late still count, because phones show the
  /// question a moment after it starts.
  static const _grace = Duration(seconds: 2);

  /// How many tables guests see among the best.
  static const _shownScores = 10;

  /// The quiz as the staff see it: with everything, also if somebody forgot to
  /// end it.
  Future<TriviaStateDto> loadForStaff() async =>
      _show(await _read(isStaff: true), null, isStaff: true);

  /// The quiz as the table with this [code] sees it, or as everyone does.
  /// Nothing in it helps with an answer that is still open.
  ///
  /// In a full pub hundreds of phones ask every second, so those that ask while
  /// the quiz is being read share one answer from the database.
  Future<TriviaStateDto> loadForGuests(TableCode? code) async =>
      _show(await (_reading ??= _readOnce()), code, isStaff: false);

  /// The quiz that is being read for guests right now.
  Future<_Quiz?>? _reading;

  Future<_Quiz?> _readOnce() {
    late final Future<_Quiz?> reading;
    return reading = _read(isStaff: false).whenComplete(() {
      if (identical(_reading, reading)) {
        _reading = null;
      }
    });
  }

  /// Runs [change]. Whoever asks after it must not get what was read before it,
  /// or a table would not see its own answer.
  Future<T> _changing<T>(Future<T> Function() change) async {
    try {
      return await change();
    } finally {
      _reading = null;
    }
  }

  Future<_Quiz?> _read({required bool isStaff}) async {
    final games = await _database.execute('''
SELECT g.id::text, g.phase, g.number,
  (SELECT count(*) FROM trivia_rounds r WHERE r.game_id = g.id)::int4,
  g.seconds,
  (extract(epoch FROM clock_timestamp() - g.phase_at) * 1000)::int8,
  r.question::jsonb, r.answers, r.correct
FROM trivia_games g
LEFT JOIN trivia_rounds r ON r.game_id = g.id AND r.number = g.number
WHERE (g.phase <> 'finished' OR g.phase_at > now() - interval '30 minutes')
${isStaff ? '' : "AND g.phase_at > now() - interval '6 hours'"}
ORDER BY g.phase = 'finished' LIMIT 1''');
    if (games.isEmpty) {
      return null;
    }
    final game = games.single;
    return (
      game: game,
      teams: await _teams(game[0]! as String, number: game[2]! as int),
    );
  }

  static TriviaStateDto _show(
    _Quiz? quiz,
    TableCode? code, {
    required bool isStaff,
  }) {
    if (quiz == null) {
      return const TriviaStateDto(null);
    }
    final (:game, :teams) = quiz;
    final id = game[0]! as String;
    final phase = TriviaPhase.fromName(game[1]! as String);
    final number = game[2]! as int;
    final limit = Duration(seconds: game[4]! as int);
    final answers = [for (final team in teams) ?team.answer];
    final isAsked = phase == .question || phase == .reveal;
    final showsAnswer = isStaff || phase == .reveal;
    final showsScores = isStaff || phase == .reveal || phase == .finished;
    final options = isAsked ? readAnswers(game[7]) : const <LocalizedText>[];
    final mine = code == null
        ? null
        : teams.where((team) => team.code == code.value).firstOrNull;
    return TriviaStateDto(
      TriviaGameDto(
        id: id,
        phase: phase,
        number: number,
        count: game[3]! as int,
        question: isAsked
            ? AskedQuestionDto(
                text: readText(game[6]),
                answers: options,
                limit: limit,
                left: phase == .question
                    ? _left(limit, game[5]! as int)
                    : Duration.zero,
                correct: showsAnswer ? game[8]! as int : null,
                picks: [
                  if (showsAnswer)
                    for (final (index, _) in options.indexed)
                      answers.where((answer) => answer == index).length,
                ],
              )
            : null,
        teams: teams.length,
        answered: isAsked ? answers.length : 0,
        scores: [
          if (showsScores)
            for (final team in teams.take(
              isStaff ? teams.length : _shownScores,
            ))
              team.score,
        ],
        mine: mine == null
            ? null
            : MyTriviaDto(
                answer: isAsked ? mine.answer : null,
                points: phase == .reveal ? mine.lastPoints : null,
                score: showsScores ? mine.score : null,
              ),
      ),
    );
  }

  static Duration _left(Duration limit, int elapsedMs) => Duration(
    milliseconds: (limit.inMilliseconds - elapsedMs).clamp(
      0,
      limit.inMilliseconds,
    ),
  );

  /// The tables that play, the best first. Counts no answers after question
  /// [number], because the quiz can have moved on since that was read.
  Future<List<_Team>> _teams(String gameId, {required int number}) async {
    final rows = await _database.execute(
      Sql.named('''
SELECT rank() OVER (ORDER BY coalesce(sum(a.points), 0) DESC)::int4,
  t.name::text, t.zone::text, coalesce(sum(a.points), 0)::int4,
  max(a.answer) FILTER (WHERE a.number = @number:int4),
  max(a.points) FILTER (WHERE a.number = @number:int4),
  t.code
FROM trivia_teams p JOIN venue_tables t ON t.id = p.table_id
LEFT JOIN trivia_answers a
  ON a.game_id = p.game_id AND a.table_id = p.table_id
  AND a.number <= @number:int4
WHERE p.game_id = @id:uuid
GROUP BY t.id
ORDER BY 1, t.zone COLLATE natural_order NULLS FIRST,
  t.name COLLATE natural_order, t.id'''),
      parameters: {'id': gameId, 'number': number},
    );
    return [
      for (final row in rows)
        (
          score: TriviaScoreDto(
            place: row[0]! as int,
            table: GuestTableDto(
              name: row[1]! as String,
              zone: row[2] as String?,
            ),
            points: row[3]! as int,
          ),
          answer: row[4] as int?,
          lastPoints: row[5] as int?,
          code: row[6]! as String,
        ),
    ];
  }

  /// Opens a quiz with [count] questions, and forgets the last one.
  Future<ApiResult<void>> start({required int count, required int seconds}) =>
      _changing(() => _start(count: count, seconds: seconds));

  Future<ApiResult<void>> _start({
    required int count,
    required int seconds,
  }) async {
    try {
      return await _database.runTx((tx) async {
        await tx.execute("DELETE FROM trivia_games WHERE phase = 'finished'");
        final game = await tx.execute(
          Sql.named(
            'INSERT INTO trivia_games (seconds) VALUES (@seconds:int4) '
            'RETURNING id::text',
          ),
          parameters: {'seconds': seconds},
        );
        // By day, or questions from one evening would always come together.
        // The lock keeps them from being deleted until the copies are there.
        final rounds = await tx.execute(
          Sql.named('''
INSERT INTO trivia_rounds
  (game_id, number, question_id, question, answers, correct)
SELECT @game:uuid, row_number() OVER (ORDER BY random()), id, question,
  answers, correct
FROM (
  SELECT id, question, answers, correct FROM trivia_questions
  ORDER BY date_trunc('day', last_asked_at) NULLS FIRST, random()
  LIMIT @count:int4 FOR KEY SHARE
) picked'''),
          parameters: {'game': game.single.single, 'count': count},
        );
        if (rounds.affectedRows < count) {
          await tx.rollback();
          return Err(_tooFew);
        }
        return const Ok(null);
      });
    } on UniqueViolationException catch (e) {
      if (e.constraintName != 'trivia_games_one_open_idx') {
        rethrow;
      }
      return Err(_isOn);
    }
  }

  /// Moves the quiz called [id] on, if it still is where the host saw it.
  /// Returns whether it did.
  Future<bool> advance(
    String id, {
    required TriviaPhase phase,
    required int number,
  }) async {
    if (!isUuid(id)) {
      return false;
    }
    return await _changing(
      () => _database.runTx((tx) async {
        final moved = await tx.execute(
          Sql.named('''
UPDATE trivia_games g SET
  phase = CASE
    WHEN phase = 'question' THEN 'reveal'
    WHEN EXISTS (
      SELECT 1 FROM trivia_rounds r
      WHERE r.game_id = g.id AND r.number = g.number + 1
    ) THEN 'question'
    ELSE 'finished'
  END,
  number = CASE
    WHEN phase <> 'question' AND EXISTS (
      SELECT 1 FROM trivia_rounds r
      WHERE r.game_id = g.id AND r.number = g.number + 1
    ) THEN number + 1
    ELSE number
  END,
  phase_at = clock_timestamp()
WHERE id = @id:uuid AND phase = @phase:text AND number = @number:int4
  AND phase <> 'finished'
RETURNING phase, number'''),
          parameters: {'id': id, 'phase': phase.name, 'number': number},
        );
        if (moved.isEmpty) {
          return false;
        }
        if (moved.single.first == TriviaPhase.question.name) {
          await tx.execute(
            Sql.named('''
UPDATE trivia_questions q SET last_asked_at = now() FROM trivia_rounds r
WHERE r.game_id = @id:uuid AND r.number = @number:int4
  AND q.id = r.question_id'''),
            parameters: {'id': id, 'number': moved.single.last},
          );
        }
        return true;
      }),
    );
  }

  /// Ends the quiz called [id]. Without a question, nobody has won, so nothing
  /// is left of it. Returns whether it was still on.
  Future<bool> end(String id) async {
    if (!isUuid(id)) {
      return false;
    }
    return await _changing(
      () => _database.runTx((tx) async {
        final deleted = await tx.execute(
          Sql.named(
            "DELETE FROM trivia_games WHERE id = @id:uuid AND phase = 'lobby'",
          ),
          parameters: {'id': id},
        );
        if (deleted.affectedRows > 0) {
          return true;
        }
        final ended = await tx.execute(
          Sql.named('''
UPDATE trivia_games SET phase = 'finished', phase_at = clock_timestamp()
WHERE id = @id:uuid AND phase <> 'finished' '''),
          parameters: {'id': id},
        );
        return ended.affectedRows > 0;
      }),
    );
  }

  /// Takes the table with this [code] into the quiz, if one is on. Returns
  /// whether it is new there.
  Future<ApiResult<bool>> join(TableCode code) async {
    final rows = await _changing(
      () => _database.execute(
        Sql.named('''
WITH found AS (
  SELECT id FROM venue_tables WHERE code = @code:text FOR KEY SHARE
), game AS (
  SELECT id FROM trivia_games WHERE phase <> 'finished' FOR KEY SHARE
), added AS (
  INSERT INTO trivia_teams (game_id, table_id)
  SELECT game.id, found.id FROM game, found
  ON CONFLICT DO NOTHING RETURNING 1
)
SELECT EXISTS (SELECT 1 FROM added) FROM found'''),
        parameters: {'code': code.value},
      ),
    );
    return rows.isEmpty ? Err(_noTable) : Ok(rows.single.single! as bool);
  }

  /// Keeps the answer of a table to the question on the screen, unless it has
  /// one. Returns whether it is new. The table plays from then on, but not if
  /// this fails.
  Future<ApiResult<bool>> answer(AnswerTriviaRequest request) async {
    if (!isUuid(request.gameId)) {
      return Err(_tooLate);
    }
    return await _changing(
      () => _database.runTx((tx) async {
        // The lock holds the host back, so that nobody sees the right answer
        // while one is on its way in.
        final rounds = await tx.execute(
          Sql.named('''
SELECT g.seconds,
  (extract(epoch FROM clock_timestamp() - g.phase_at) * 1000)::int8,
  r.correct, jsonb_array_length(r.answers), g.phase
FROM trivia_games g
JOIN trivia_rounds r ON r.game_id = g.id AND r.number = g.number
WHERE g.id = @game:uuid AND g.number = @number:int4 FOR SHARE OF g'''),
          parameters: {'game': request.gameId, 'number': request.number},
        );
        if (rounds.isEmpty) {
          return Err(_tooLate);
        }
        final [seconds, elapsedMs, correct, count, phase] = rounds.single;
        final key = {
          'game': request.gameId,
          'number': request.number,
          'code': request.tableCode.value,
        };
        Future<bool> hasAnswer() async {
          final rows = await tx.execute(
            Sql.named('''
SELECT 1 FROM trivia_answers a JOIN venue_tables t ON t.id = a.table_id
WHERE a.game_id = @game:uuid AND a.number = @number:int4
  AND t.code = @code:text'''),
            parameters: key,
          );
          return rows.isNotEmpty;
        }

        if (await hasAnswer()) {
          return const Ok(false); // The first one counts.
        }
        final limit = Duration(seconds: seconds! as int);
        final elapsed = Duration(milliseconds: elapsedMs! as int);
        if (phase != TriviaPhase.question.name || elapsed > limit + _grace) {
          return Err(_tooLate);
        }
        if (request.answer < 0 || request.answer >= (count! as int)) {
          return Err(_noAnswer);
        }
        await tx.execute(
          Sql.named('''
INSERT INTO trivia_teams (game_id, table_id)
SELECT @game:uuid, id FROM venue_tables WHERE code = @code:text FOR KEY SHARE
ON CONFLICT DO NOTHING'''),
          parameters: {'game': request.gameId, 'code': request.tableCode.value},
        );
        final added = await tx.execute(
          Sql.named('''
INSERT INTO trivia_answers (game_id, number, table_id, answer, points)
SELECT p.game_id, @number:int4, p.table_id, @answer:int4, @points:int4
FROM trivia_teams p JOIN venue_tables t ON t.id = p.table_id
WHERE p.game_id = @game:uuid AND t.code = @code:text FOR KEY SHARE OF p
ON CONFLICT DO NOTHING'''),
          parameters: {
            ...key,
            'answer': request.answer,
            'points': request.answer == correct
                ? triviaPoints(elapsed, limit: limit)
                : 0,
          },
        );
        if (added.affectedRows > 0) {
          return const Ok(true);
        }
        // Another phone at the table was faster, or the table is gone.
        return await hasAnswer() ? const Ok(false) : Err(_noTable);
      }),
    );
  }
}

typedef _Team = ({
  TriviaScoreDto score,

  /// Its answer to the question on the screen, and what that is worth.
  int? answer,
  int? lastPoints,

  /// Only to find a guest's own table. Never send it to anyone.
  String code,
});

/// The row of the quiz, and the tables that play.
typedef _Quiz = ({ResultRow game, List<_Team> teams});

final _isOn = ApiError(
  code: .conflict,
  message: 'There is a quiz already. End it first.',
  fieldErrors: const {'game': 'taken'},
);
final _tooFew = ApiError(
  code: .conflict,
  message: 'There are not that many questions.',
  fieldErrors: const {'count': 'invalid'},
);
final _tooLate = ApiError(
  code: .conflict,
  message: 'Nobody can answer this question any more.',
);
final _noAnswer = ApiError(
  code: .validationFailed,
  message: 'There is no such answer.',
  fieldErrors: const {'answer': 'invalid'},
);
final _noTable = ApiError(
  code: .notFound,
  message: 'This code does not belong to a table any more.',
);
