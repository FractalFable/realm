/// The most characters in a question to the assistant.
const maxAssistantQuestionLength = 1000;

/// The most characters in an answer of the assistant.
const maxAssistantAnswerLength = 8000;

/// The most messages of a conversation that the assistant gets, the newest
/// question included.
const maxAssistantMessages = 20;

/// [input] as it is sent to the assistant, or `null` if there is nothing in it
/// or too much.
String? normalizeAssistantQuestion(String input) {
  final question = input.trim();
  return question.isEmpty || question.length > maxAssistantQuestionLength
      ? null
      : question;
}
