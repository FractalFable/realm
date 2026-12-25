import 'dart:math';

import 'package:meta/meta.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// How far a change is that the assistant suggested.
enum ChangeStatus {
  /// The person has not decided.
  open,

  /// It is on its way to the server.
  sending,

  /// The server has made it.
  done,

  /// The person does not want it.
  dismissed,

  /// It did not work, and it is safe to try again.
  failed,

  /// Nobody knows whether the server has made it, and a second try could make
  /// it twice.
  unclear,

  /// It was never sent, because another delivery of the same thing is on its
  /// way or [unclear].
  held,
}

/// A change that the assistant suggested, and what became of it.
@immutable
class SuggestedChange {
  /// Creates a change that is still [ChangeStatus.open], or further.
  const SuggestedChange(this.proposal, {this.status = .open, this.error});

  /// What would change.
  final AssistantProposalDto proposal;

  /// How far it is.
  final ChangeStatus status;

  /// Why it has [ChangeStatus.failed].
  final ApiError? error;

  /// Whether the person can still confirm it.
  bool get canConfirm => status == .open || status == .failed;

  @override
  bool operator ==(Object other) =>
      other is SuggestedChange &&
      other.proposal == proposal &&
      other.status == status &&
      other.error == error;

  @override
  int get hashCode => Object.hash(proposal, status, error);
}

/// Whether [error] means that the server has certainly changed nothing.
bool isDefiniteRefusal(ApiError error) => switch (error.code) {
  .badRequest ||
  .validationFailed ||
  .notFound ||
  .conflict ||
  .unauthorized ||
  .forbidden ||
  .rateLimited => true,
  _ => false,
};

/// A question, and the answer once there is one.
@immutable
class Exchange {
  /// Creates an exchange without an answer, or with one.
  const Exchange(this.question, {this.answer, this.changes = const []});

  /// What the person asked.
  final String question;

  /// What the assistant said. `null` while there is no answer, and empty if it
  /// only suggests [changes].
  final String? answer;

  /// What it suggested.
  final List<SuggestedChange> changes;

  /// Copies this with [change] instead of the one at [index].
  Exchange withChange(int index, SuggestedChange change) => Exchange(
    question,
    answer: answer,
    changes: List.unmodifiable([...changes]..[index] = change),
  );

  @override
  bool operator ==(Object other) =>
      other is Exchange &&
      other.question == question &&
      other.answer == answer &&
      other.changes.length == changes.length &&
      Iterable<int>.generate(changes.length)
          .every((i) => other.changes[i] == changes[i]);

  @override
  int get hashCode => Object.hash(question, answer, Object.hashAll(changes));
}

/// The messages to send for [exchanges], of which the last has no answer yet.
/// The oldest are left out if there are too many.
List<AssistantMessageDto> messagesFor(List<Exchange> exchanges) {
  // An odd number, so that a question comes first.
  const most = (maxAssistantMessages + 1) ~/ 2;
  return [
    for (final exchange in exchanges.skip(max(0, exchanges.length - most))) ...[
      AssistantMessageDto(exchange.question, isQuestion: true),
      if (exchange.answer case final answer?)
        AssistantMessageDto(
          _withOutcome(answer, exchange.changes),
          isQuestion: false,
        ),
    ],
  ];
}

/// Tells the assistant also what became of its suggestions, or it would not
/// know, and suggest a delivery again.
String _withOutcome(String answer, List<SuggestedChange> changes) {
  final outcome = [
    for (final SuggestedChange(:proposal, :status) in changes)
      '(Button: ${switch (proposal) {
        AvailabilityProposalDto(:final itemName, :final isAvailable) => 'mark ${itemName.resolve('en')} as ${isAvailable ? 'available' : 'sold out'}',
        DeliveryProposalDto(:final stockName, :final count) => 'add $count x $stockName to the stock',
      }}. ${switch (status) {
        .open => 'Not confirmed yet.',
        .sending => 'Confirmed and on its way. Do not suggest it again.',
        .done => 'Confirmed and done.',
        .dismissed => 'The person did not want it.',
        .failed => 'Confirmed, but it did not work.',
        .held => 'Not sent, because another delivery of it is unclear. Do not suggest it again: the person has to look at the stock first.',
        .unclear => 'Confirmed, but it is unclear if it worked. Do not suggest it again: the person has to look at the stock first.',
      }})',
  ].join('\n');
  final text = [answer, outcome].where((part) => part.isNotEmpty).join('\n');
  if (text.length <= maxAssistantAnswerLength) {
    return text;
  }
  // A character can take two places. The outcome matters more than the rest.
  const half = maxAssistantAnswerLength ~/ 2 - 1;
  final runes = text.runes.toList();
  return String.fromCharCodes(
    runes.length <= half ? runes : runes.skip(runes.length - half),
  );
}
