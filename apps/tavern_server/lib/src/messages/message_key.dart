import 'package:http/http.dart' as http;
import 'package:realm_core/realm_core.dart';
import 'package:tavern_core/tavern_core.dart';

import 'email_senders.dart';
import 'message_sender.dart';
import 'sms_senders.dart';

/// Reads a [ServiceKey] for messages through [channel], or returns `null` for
/// any other key. For emails:
///
/// - `resend:<sender's address>:<API key>`
/// - `brevo:<sender's address>:<API key>`
///
/// For text messages, where the country code is that of phone numbers without one:
///
/// - `twilio:<sender>:<country code>:<account SID>:<auth token>`
/// - `brevo:<sender>:<country code>:<API key>`
///
/// Tests run a [standIn] for all of them on this computer.
MessageSender? openMessageSender(
  MessageChannel channel,
  String key, {
  required http.Client client,
  Uri? standIn,
}) {
  Uri url(String host, String path) =>
      standIn?.resolve('/$host$path') ?? Uri.https(host, path);
  return switch ((channel, ServiceKey.tryParse(key))) {
    (
      .email,
      ServiceKey(
        name: final name && ('resend' || 'brevo'),
        parts: [final from, final secret],
      ),
    )
        when normalizeGuestEmail(from) != null && _isHeader(secret) =>
      name == 'resend'
          ? ResendEmail(
              client,
              url: url('api.resend.com', '/emails'),
              from: from,
              key: secret,
            )
          : BrevoEmail(
              client,
              url: url('api.brevo.com', '/v3/smtp/email'),
              from: from,
              key: secret,
            ),
    (
      .sms,
      ServiceKey(
        name: 'twilio',
        parts: [final from, final country, final account, final token],
      ),
    )
        when (isSmsSender(from) || isTwilioService(from)) &&
            isTwilioAccount(account) =>
      switch (normalizeCountryCode(country)) {
        null => null,
        final code => TwilioSms(
          client,
          url: url(
            'api.twilio.com',
            '/2010-04-01/Accounts/$account/Messages.json',
          ),
          from: from,
          countryCode: code,
          account: account,
          token: token,
        ),
      },
    (
      .sms,
      ServiceKey(
        name: 'brevo',
        parts: [final from, final country, final secret],
      ),
    )
        when isSmsSender(from) && _isHeader(secret) =>
      switch (normalizeCountryCode(country)) {
        null => null,
        final code => BrevoSms(
          client,
          url: url('api.brevo.com', '/v3/transactionalSMS/send'),
          from: from,
          countryCode: code,
          key: secret,
        ),
      },
    _ => null,
  };
}

/// Whether [secret] can be sent. The parts of a [ServiceKey] can have any
/// character in them.
bool _isHeader(String secret) => RegExp(r'^[!-~]+$').hasMatch(secret);
