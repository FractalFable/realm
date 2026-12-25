import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'tables.dart';

/// A quiz as one table, or the staff, can see it now.
@immutable
class TriviaGameDto({
  required final String id,
  required final TriviaPhase phase,

  /// Which question it is at, from 1, or 0 before the first.
  required final int number,

  /// How many questions it has.
  required final int count,

  /// The question on the screen, or `null` before the first and after the last.
  required final AskedQuestionDto? question,

  /// How many tables play.
  required final int teams,

  /// How many of them have answered the question.
  required final int answered,

  /// The best tables first. Guests get only those, and not while they answer.
  required List<TriviaScoreDto> scores,

  /// The table that asks, or `null` if it does not play.
  required final MyTriviaDto? mine,
}) {
  /// Decodes a [TriviaGameDto] from JSON.
  factory TriviaGameDto.fromJson(Map<String, Object?> json) => TriviaGameDto(
    id: field(json, 'id'),
    phase: TriviaPhase.fromName(field(json, 'phase')),
    number: field(json, 'number'),
    count: field(json, 'count'),
    question: _optional(json, 'question', AskedQuestionDto.fromJson),
    teams: field(json, 'teams'),
    answered: field(json, 'answered'),
    scores: listField(json, 'scores', TriviaScoreDto.fromJson),
    mine: _optional(json, 'mine', MyTriviaDto.fromJson),
  );

  final List<TriviaScoreDto> scores = List.unmodifiable(scores);

  /// Serializes this quiz to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'phase': phase.name,
    'number': number,
    'count': count,
    'question': ?question?.toJson(),
    'teams': teams,
    'answered': answered,
    'scores': [for (final score in scores) score.toJson()],
    'mine': ?mine?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is TriviaGameDto &&
      other.id == id &&
      other.phase == phase &&
      other.number == number &&
      other.count == count &&
      other.question == question &&
      other.teams == teams &&
      other.answered == answered &&
      listEquals(other.scores, scores) &&
      other.mine == mine;

  @override
  int get hashCode =>
      Object.hash(id, phase, number, count, question, teams, answered, mine);

  @override
  String toString() => 'TriviaGameDto(${toJson()})';
}

/// The question that a quiz is at.
@immutable
class AskedQuestionDto({
  required final LocalizedText text,
  required List<LocalizedText> answers,

  /// How long tables have.
  required final Duration limit,

  /// How much of it was left when the server answered. It says this instead of
  /// a time, because clocks of phones can be wrong.
  required final Duration left,

  /// The place of the right one in [answers]. Guests get `null` until the
  /// answer is shown.
  required final int? correct,

  /// How many tables chose each of the [answers], or empty as for [correct].
  required List<int> picks,
}) {
  /// Decodes an [AskedQuestionDto] from JSON.
  factory AskedQuestionDto.fromJson(Map<String, Object?> json) =>
      AskedQuestionDto(
        text: LocalizedText.fromJson(field(json, 'text')),
        answers: listField(json, 'answers', LocalizedText.fromJson),
        limit: Duration(milliseconds: field(json, 'limitMs')),
        left: Duration(milliseconds: field(json, 'leftMs')),
        correct: field(json, 'correct'),
        picks: listField<int, int>(json, 'picks', (count) => count),
      );

  final List<LocalizedText> answers = List.unmodifiable(answers);
  final List<int> picks = List.unmodifiable(picks);

  /// Serializes this question to JSON.
  Map<String, Object?> toJson() => {
    'text': text.toJson(),
    'answers': [for (final answer in answers) answer.toJson()],
    'limitMs': limit.inMilliseconds,
    'leftMs': left.inMilliseconds,
    'correct': ?correct,
    'picks': picks,
  };

  @override
  bool operator ==(Object other) =>
      other is AskedQuestionDto &&
      other.text == text &&
      listEquals(other.answers, answers) &&
      other.limit == limit &&
      other.left == left &&
      other.correct == correct &&
      listEquals(other.picks, picks);

  @override
  int get hashCode => Object.hash(text, limit, left, correct);
}

/// How a table is doing.
@immutable
class const TriviaScoreDto({
  /// From 1. Tables with as many points share a place.
  required final int place,
  required final GuestTableDto table,
  required final int points,
}) {
  /// Decodes a [TriviaScoreDto] from JSON.
  factory TriviaScoreDto.fromJson(Map<String, Object?> json) => TriviaScoreDto(
    place: field(json, 'place'),
    table: GuestTableDto.fromJson(field(json, 'table')),
    points: field(json, 'points'),
  );

  /// Serializes this score to JSON.
  Map<String, Object?> toJson() => {
    'place': place,
    'table': table.toJson(),
    'points': points,
  };

  @override
  bool operator ==(Object other) =>
      other is TriviaScoreDto &&
      other.place == place &&
      other.table == table &&
      other.points == points;

  @override
  int get hashCode => Object.hash(place, table, points);
}

/// What only the table that asks gets to know.
@immutable
class const MyTriviaDto({
  /// Its answer to the question, or `null` if it has none.
  required final int? answer,

  /// What that answer was worth, or `null` until the right one is shown.
  required final int? points,

  /// Its place among all, or `null` until then.
  required final TriviaScoreDto? score,
}) {
  /// Decodes a [MyTriviaDto] from JSON.
  factory MyTriviaDto.fromJson(Map<String, Object?> json) => MyTriviaDto(
    answer: field(json, 'answer'),
    points: field(json, 'points'),
    score: _optional(json, 'score', TriviaScoreDto.fromJson),
  );

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {
    'answer': ?answer,
    'points': ?points,
    'score': ?score?.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is MyTriviaDto &&
      other.answer == answer &&
      other.points == points &&
      other.score == score;

  @override
  int get hashCode => Object.hash(answer, points, score);
}

/// The quiz that is on, or was until a moment ago.
@immutable
class const TriviaStateDto(final TriviaGameDto? game) {
  /// Decodes a [TriviaStateDto] from JSON.
  factory TriviaStateDto.fromJson(Map<String, Object?> json) =>
      TriviaStateDto(_optional(json, 'game', TriviaGameDto.fromJson));

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {'game': ?game?.toJson()};

  @override
  bool operator ==(Object other) =>
      other is TriviaStateDto && other.game == game;

  @override
  int get hashCode => game.hashCode;
}

/// Asks for the quiz as a table sees it, or as everyone does without one.
@immutable
class const TriviaStateRequest(final TableCode? tableCode) {
  /// Decodes a [TriviaStateRequest] from JSON.
  factory TriviaStateRequest.fromJson(Map<String, Object?> json) =>
      TriviaStateRequest(switch (json['tableCode']) {
        null => null,
        final code => TableCode.fromJson(code),
      });

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'tableCode': ?tableCode?.toJson()};
}

/// Takes a table into the quiz.
@immutable
class const JoinTriviaRequest(final TableCode tableCode) {
  /// Decodes a [JoinTriviaRequest] from JSON.
  factory JoinTriviaRequest.fromJson(Map<String, Object?> json) =>
      JoinTriviaRequest(TableCode.fromJson(json['tableCode']));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'tableCode': tableCode.toJson()};
}

/// Answers a question for a table.
@immutable
class const AnswerTriviaRequest({
  required final TableCode tableCode,
  required final String gameId,

  /// Which question, so that a late answer never counts for the next one.
  required final int number,

  /// The place of the chosen one among the answers, from 0.
  required final int answer,
}) {
  /// Decodes an [AnswerTriviaRequest] from JSON.
  factory AnswerTriviaRequest.fromJson(Map<String, Object?> json) =>
      AnswerTriviaRequest(
        tableCode: TableCode.fromJson(json['tableCode']),
        gameId: field(json, 'gameId'),
        number: field(json, 'number'),
        answer: field(json, 'answer'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tableCode': tableCode.toJson(),
    'gameId': gameId,
    'number': number,
    'answer': answer,
  };
}

/// Opens a quiz with random questions, those first that were not asked for the
/// longest time.
@immutable
class const StartTriviaRequest({
  required final int count,

  /// How long tables have for each question.
  required final int seconds,
}) {
  /// Decodes a [StartTriviaRequest] from JSON.
  factory StartTriviaRequest.fromJson(Map<String, Object?> json) =>
      StartTriviaRequest(
        count: field(json, 'count'),
        seconds: field(json, 'seconds'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'count': count, 'seconds': seconds};
}

/// Moves a quiz on from what the host sees, so that a double tap, or a second
/// host, never skips anything.
@immutable
class const AdvanceTriviaRequest({
  required final String gameId,
  required final TriviaPhase phase,
  required final int number,
}) {
  /// Decodes an [AdvanceTriviaRequest] from JSON.
  factory AdvanceTriviaRequest.fromJson(Map<String, Object?> json) =>
      AdvanceTriviaRequest(
        gameId: field(json, 'gameId'),
        phase: TriviaPhase.fromName(field(json, 'phase')),
        number: field(json, 'number'),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'gameId': gameId,
    'phase': phase.name,
    'number': number,
  };
}

/// Ends a quiz early.
@immutable
class const EndTriviaRequest(final String gameId) {
  /// Decodes an [EndTriviaRequest] from JSON.
  factory EndTriviaRequest.fromJson(Map<String, Object?> json) =>
      EndTriviaRequest(field(json, 'gameId'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'gameId': gameId};
}

T? _optional<T>(
  Map<String, Object?> json,
  String key,
  T Function(Map<String, Object?> json) decode,
) => switch (field<Map<String, Object?>?>(json, key)) {
  null => null,
  final value => decode(value),
};
