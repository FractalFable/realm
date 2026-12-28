import 'package:http/http.dart' as http;

import 'message_http.dart';
import 'message_sender.dart';

/// Sends emails through Resend.
class ResendEmail(
  final http.Client _client, {
  required final Uri _url,

  /// The venue's address, on a domain that Resend knows.
  required final String _from,
  required final String _key,
}) implements MessageSender {
  @override
  Future<void> send(OutgoingMessage message) => postMessage(
    _client,
    _url,
    headers: {'authorization': 'Bearer $_key', 'idempotency-key': message.id},
    json: {
      // In quotes, a name can have almost any character.
      'from':
          '"${message.fromName.replaceAll(RegExp(r'["\\<>\x00-\x1f]'), '')}" '
          '<$_from>',
      'to': [message.to],
      'subject': message.subject,
      'text': message.text,
    },
    explain: (status, code, reason) => switch (code) {
      // Trying again in a few minutes does not help.
      'daily_quota_exceeded' ||
      'monthly_quota_exceeded' => MessageException(.limit, reason),
      'restricted_api_key' ||
      'suspended_api_key' ||
      'invalid_permission' => MessageException(.key, reason),
      // An earlier try has arrived, such as one before the server stopped.
      'concurrent_idempotent_requests' ||
      'invalid_idempotent_request' => MessageException(null, reason),
      // The sender or the guest's address, and it does not say which. With 403,
      // it is the sender.
      'validation_error' when status != 403 && status != 401 =>
        MessageException(null, reason),
      'invalid_parameter' ||
      'missing_required_field' => MessageException(null, reason),
      _ => null,
    },
  );
}

/// Sends emails through Brevo.
class BrevoEmail(
  final http.Client _client, {
  required final Uri _url,

  /// The venue's address, which Brevo has to know.
  required final String _from,
  required final String _key,
}) implements MessageSender {
  @override
  Future<void> send(OutgoingMessage message) => postMessage(
    _client,
    _url,
    headers: {'api-key': _key, 'accept': 'application/json'},
    json: {
      'sender': {'email': _from, 'name': message.fromName},
      'to': [
        {'email': message.to},
      ],
      'subject': message.subject,
      'textContent': message.text,
    },
    explain: explainBrevo,
  );
}

/// What Brevo's own names for errors mean, for emails and text messages.
MessageException? explainBrevo(int status, String code, String reason) =>
    switch (code) {
      'not_enough_credits' => MessageException(.limit, reason),
      'unauthorized' ||
      'permission_denied' ||
      'account_under_validation' => MessageException(.key, reason),
      // The sender or the guest's address or number, and it does not say which.
      'invalid_parameter' => MessageException(null, reason),
      _ => null,
    };
