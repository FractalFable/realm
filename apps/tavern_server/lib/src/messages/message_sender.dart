import 'package:tavern_core/tavern_core.dart';

/// A text for one person.
class const OutgoingMessage({
  /// Tells this message from every other one, so that a service that knows it
  /// already does not deliver it twice.
  required final String id,

  /// An email address, or a phone number with or without its country code.
  required final String to,

  /// Who writes, such as the venue's name. A text message has no room for it.
  required final String fromName,

  /// What the message is about. A text message has no room for it.
  required final String subject,
  required final String text,
});

/// Delivers messages through the venue's account at some service. It knows
/// nothing about what is in them.
abstract interface class MessageSender {
  /// Hands [message] over. Returns once the service has taken it, which does not
  /// mean that it has arrived. Throws only a [MessageException].
  Future<void> send(OutgoingMessage message);
}

/// Why a message did not go out, or may not have.
class const MessageException(
  /// What is wrong with the service or the account, or `null` if it is only about
  /// this message, such as a phone number that does not exist.
  final ServiceProblem? problem,

  /// For whoever runs the server. Never has a key, an address, or a text in it.
  final String reason, {

  /// Whether the service has certainly not taken it, and may do so later.
  final bool canRetry = false,
}) implements Exception {
  @override
  String toString() => 'MessageException: $reason';
}
