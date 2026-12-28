import 'package:realm_core/realm_core.dart';
import 'package:tavern_core/tavern_core.dart';

import 'integrations_strings.dart';

/// One text that an admin copies from the service's website.
class KeyField {
  /// Creates a field.
  const KeyField(this.id, this.label, {this.isSecret = true, this.check});

  /// Names the field in keys and semantics.
  final String id;

  /// What the service calls it.
  final String Function(IntegrationsStrings strings) label;

  /// Whether to hide what is typed.
  final bool isSecret;

  /// Says what is wrong with a text, or returns `null`. Without it, the text
  /// must have no spaces or special characters.
  final String? Function(IntegrationsStrings strings, String text)? check;
}

/// What to ask for if a service needs more than one text. They are saved
/// together as a [ServiceKey].
class KeyForm {
  /// Creates a form.
  const KeyForm({
    required this.service,
    required this.name,
    required this.fields,
    this.testName,
    this.note,
  });

  /// The service, as people know it.
  final String service;

  /// The name of the [ServiceKey].
  final String name;

  /// The name instead for an account that moves no real money, if there are
  /// such accounts.
  final String? testName;

  /// The parts of the [ServiceKey], in the same order.
  final List<KeyField> fields;

  /// What else to know.
  final String Function(IntegrationsStrings strings)? note;

  /// The forms for [provider], one for each service that it can be.
  static List<KeyForm> of(IntegrationProvider provider) => switch (provider) {
    .aiLlm => [_anthropic, _openai],
    .payments => [_besteron],
    .posFiscal => [_eblagajna],
    .email => [_resend, _brevoEmail],
    .sms => [_twilio, _brevoSms],
  };
}

final _anthropic = KeyForm(
  service: 'Anthropic',
  name: 'anthropic',
  fields: [
    KeyField('model', (strings) => strings.model, isSecret: false),
    KeyField('api_key', (strings) => strings.key),
  ],
);

final _openai = KeyForm(
  service: 'OpenAI',
  name: 'openai',
  note: (strings) => strings.compatible,
  fields: [
    KeyField(
      'server',
      (strings) => '${strings.serverAddress} (api.openai.com/v1)',
      isSecret: false,
      check: (strings, text) =>
          _llmServer.hasMatch(text.trim()) ? null : strings.invalidAddress,
    ),
    KeyField('model', (strings) => strings.model, isSecret: false),
    KeyField('api_key', (strings) => strings.key),
  ],
);

/// The addresses that the server connects to: with TLS, or on its own machine.
final _llmServer = RegExp(
  r'^(https://|http://(?=127\.0\.0\.1[:/]))?' // realm-allow-url: a pattern
  r'[\w.-]+(:\d+)?(/[\w./-]*)?$',
  caseSensitive: false,
);

final _besteron = KeyForm(
  service: 'Besteron',
  name: 'besteron',
  testName: 'besteron-test',
  fields: [
    KeyField('client_id', (strings) => strings.clientId, isSecret: false),
    KeyField('payment_key', (strings) => strings.paymentKey),
    KeyField('api_key', (strings) => strings.key),
  ],
);

final _eblagajna = KeyForm(
  service: 'eBlagajna',
  name: 'eblagajna',
  fields: [
    KeyField(
      'server',
      (strings) => '${strings.serverAddress} (api.eblagajna.com)',
      isSecret: false,
    ),
    KeyField('business_id', (strings) => strings.businessId, isSecret: false),
    KeyField('client_id', (strings) => strings.appClientId, isSecret: false),
    KeyField('client_secret', (strings) => strings.clientSecret),
  ],
);

final _senderAddress = KeyField(
  'sender',
  (strings) => strings.senderAddress,
  isSecret: false,
  check: (strings, text) =>
      normalizeGuestEmail(text) == null ? strings.invalidEmail : null,
);

final _resend = KeyForm(
  service: 'Resend',
  name: 'resend',
  note: (strings) => strings.knownSender,
  fields: [_senderAddress, KeyField('api_key', (strings) => strings.key)],
);

final _brevoEmail = KeyForm(
  service: 'Brevo',
  name: 'brevo',
  note: (strings) => strings.knownSender,
  fields: [_senderAddress, KeyField('api_key', (strings) => strings.key)],
);

final _smsSender = KeyField(
  'sender',
  (strings) => strings.smsSender,
  isSecret: false,
  check: (strings, text) =>
      isSmsSender(text.trim()) ? null : strings.invalidSmsSender,
);

/// Also one of Twilio's messaging services, for venues that have one.
final _twilioSender = KeyField(
  'sender',
  (strings) => strings.smsSender,
  isSecret: false,
  check: (strings, text) =>
      isSmsSender(text.trim()) || isTwilioService(text.trim())
      ? null
      : strings.invalidSmsSender,
);

final _countryCode = KeyField(
  'country_code',
  (strings) => strings.countryCode,
  isSecret: false,
  check: (strings, text) =>
      normalizeCountryCode(text) == null ? strings.invalidCountryCode : null,
);

final _twilio = KeyForm(
  service: 'Twilio',
  name: 'twilio',
  note: (strings) => strings.smsCost,
  fields: [
    _twilioSender,
    _countryCode,
    KeyField(
      'account_sid',
      (strings) => 'Account SID',
      isSecret: false,
      check: (strings, text) =>
          isTwilioAccount(text.trim()) ? null : strings.invalidAccount,
    ),
    KeyField('auth_token', (strings) => 'Auth token'),
  ],
);

final _brevoSms = KeyForm(
  service: 'Brevo',
  name: 'brevo',
  note: (strings) => strings.smsCost,
  fields: [
    _smsSender,
    _countryCode,
    KeyField('api_key', (strings) => strings.key),
  ],
);
