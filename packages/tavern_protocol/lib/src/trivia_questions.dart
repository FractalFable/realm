import 'package:meta/meta.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';

/// A question that the venue can ask in a quiz. Only staff get this.
@immutable
class TriviaQuestionDto({
  required final String id,
  required final LocalizedText text,
  required List<LocalizedText> answers,

  /// The place of the right one in [answers], from 0.
  required final int correct,
}) {
  /// Decodes a [TriviaQuestionDto] from JSON.
  factory TriviaQuestionDto.fromJson(Map<String, Object?> json) =>
      TriviaQuestionDto(
        id: field(json, 'id'),
        text: LocalizedText.fromJson(field(json, 'text')),
        answers: listField(json, 'answers', LocalizedText.fromJson),
        correct: _correctField(json),
      );

  final List<LocalizedText> answers = List.unmodifiable(answers);

  /// Serializes this question to JSON.
  Map<String, Object?> toJson() => {
    'id': id,
    'text': text.toJson(),
    'answers': [for (final answer in answers) answer.toJson()],
    'correct': correct,
  };

  @override
  bool operator ==(Object other) =>
      other is TriviaQuestionDto &&
      other.id == id &&
      other.text == text &&
      listEquals(other.answers, answers) &&
      other.correct == correct;

  @override
  int get hashCode => Object.hash(id, text, Object.hashAll(answers), correct);

  @override
  String toString() => 'TriviaQuestionDto(${toJson()})';
}

/// Every question of the venue.
@immutable
class TriviaQuestionsDto(List<TriviaQuestionDto> questions) {
  /// Decodes a [TriviaQuestionsDto] from JSON.
  factory TriviaQuestionsDto.fromJson(Map<String, Object?> json) =>
      TriviaQuestionsDto(
        listField(json, 'questions', TriviaQuestionDto.fromJson),
      );

  /// The newest first.
  final List<TriviaQuestionDto> questions = List.unmodifiable(questions);

  /// Serializes the questions to JSON.
  Map<String, Object?> toJson() => {
    'questions': [for (final question in questions) question.toJson()],
  };

  @override
  bool operator ==(Object other) =>
      other is TriviaQuestionsDto && listEquals(other.questions, questions);

  @override
  int get hashCode => Object.hashAll(questions);
}

/// Adds a question, or changes everything about one.
@immutable
class const SaveTriviaQuestionRequest({
  /// The question to change, or `null` for a new one.
  required final String? id,
  required final LocalizedText text,
  required final List<LocalizedText> answers,
  required final int correct,
}) {
  /// Decodes a [SaveTriviaQuestionRequest] from JSON.
  factory SaveTriviaQuestionRequest.fromJson(Map<String, Object?> json) =>
      SaveTriviaQuestionRequest(
        id: field(json, 'id'),
        text: LocalizedText.fromJson(field(json, 'text')),
        answers: listField(json, 'answers', LocalizedText.fromJson),
        correct: _correctField(json),
      );

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'id': ?id,
    'text': text.toJson(),
    'answers': [for (final answer in answers) answer.toJson()],
    'correct': correct,
  };
}

/// Names one question.
@immutable
class const TriviaQuestionIdRequest(final String id) {
  /// Decodes a [TriviaQuestionIdRequest] from JSON.
  factory TriviaQuestionIdRequest.fromJson(Map<String, Object?> json) =>
      TriviaQuestionIdRequest(field(json, 'id'));

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {'id': id};
}

int _correctField(Map<String, Object?> json) {
  final correct = field<int>(json, 'correct');
  final count = field<List<Object?>>(json, 'answers').length;
  return correct >= 0 && correct < count
      ? correct
      : throw ArgumentError.value(correct, 'correct', 'Expected an answer.');
}
