import 'package:realm_core/realm_core.dart';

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

  /// Says what is wrong with a text, or returns `null`.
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

  /// The forms for [provider], one for each service that it can be. Empty if it
  /// has a single key.
  static List<KeyForm> of(IntegrationProvider provider) => switch (provider) {
    .aiLlm => [_anthropic, _openai],
    .payments => [_besteron],
    .posFiscal => [_eblagajna],
    _ => const [],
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
