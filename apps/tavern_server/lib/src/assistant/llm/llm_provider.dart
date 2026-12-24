import 'package:meta/meta.dart';

/// A service that runs a large language model, with the venue's own key.
abstract interface class LlmProvider {
  /// The model's next turn in a conversation. Throws only an [LlmException].
  Future<LlmTurn> next(LlmRequest request);
}

/// All that the model knows when it takes its next turn.
@immutable
class const LlmRequest({
  /// What the model is there for, and its rules.
  required final String instructions,
  required final List<LlmMessage> messages,
  required final List<LlmTool> tools,
});

/// One step of a conversation.
@immutable
sealed class const LlmMessage();

/// What a person wrote.
final class const LlmQuestion(final String text) extends LlmMessage;

/// What the model answered to an earlier question.
final class const LlmAnswer(final String text) extends LlmMessage;

/// A turn that the model took just now.
final class const LlmTurn({
  /// What it says, or an empty text.
  required final String text,

  /// What it wants to use. It takes another turn once it has the results.
  required final List<LlmToolCall> calls,

  /// The turn as the service sent it. The service wants it back unchanged with
  /// the results, because there can be more in it than [text] and [calls].
  required final Object raw,
}) extends LlmMessage;

/// What came out of all the calls in an [LlmTurn].
final class const LlmToolResults(final List<LlmToolResult> results)
    extends LlmMessage;

/// Something that the model can use.
@immutable
class const LlmTool({
  required final String name,

  /// Tells the model what it does and when to use it.
  required final String description,

  /// The JSON schema of its input, which is an object. Models do not always
  /// keep to it.
  required final Map<String, Object?> inputSchema,
});

/// A model that wants to use the tool called [name].
@immutable
class const LlmToolCall({
  required final String id,
  required final String name,

  /// Not checked yet. `null` if it is not a JSON object.
  required final Map<String, Object?>? input,
});

/// What came out of one call.
@immutable
class const LlmToolResult(
  final String callId,
  final String text, {
  final bool isError = false,
});

/// Why there is no turn.
enum LlmProblem {
  /// The service does not accept the key.
  key,

  /// The service does not accept the request, such as for an unknown model.
  request,

  /// The venue's account has used up its limit, or its money.
  limit,

  /// The model does not want to answer this.
  declined,

  /// The service is down, too slow, or says something strange.
  unavailable,
}

/// The service did not give a turn. [reason] is for the server's log, and never
/// has the key or a part of the conversation in it.
@immutable
class const LlmException(final LlmProblem problem, final String reason)
    implements Exception {
  @override
  String toString() => 'LlmException(${problem.name}): $reason';
}
