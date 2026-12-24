import 'package:material_ui/material_ui.dart';
import 'package:realm_core/realm_core.dart';
import 'package:realm_protocol/realm_protocol.dart';

/// This package's texts. They move to `realm_l10n` once that package exists.
enum IntegrationsStrings {
  en(
    title: 'API keys',
    intro:
        'Keys for the services that you have a contract with. The server '
        'encrypts them, and nobody can read them here again. Guests '
        'can pay on the website once there is a key for online payments and '
        'the server has its public address. Staff can ask the assistant once '
        'there is a key for it, and they open Tavern again. Tavern uses the '
        'other keys once their feature is ready.',
    loading: 'Loading',
    retry: 'Try again',
    aiLlm: 'AI assistant',
    payments: 'Online payments',
    posFiscal: 'Till and fiscal receipts',
    email: 'Email',
    sms: 'Text messages',
    none: 'No key',
    fixed: 'Set by whoever runs the server, and can only be changed there',
    saved: 'Saved on',
    ending: 'Ends in',
    unreadable: 'The server can no longer read this key. Enter it again.',
    noMasterKey:
        'Keys cannot be saved yet. Whoever runs the server has to set '
        'REALM_MASTER_KEY first.',
    add: 'Add key',
    replace: 'Replace key',
    delete: 'Delete key',
    key: 'API key',
    clientId: 'Client ID (CID)',
    serverAddress: 'Server address',
    businessId: 'Business ID',
    appClientId: 'Client ID',
    clientSecret: 'Client secret',
    paymentKey: 'Payment key',
    testAccount: 'This is a test account. No real money moves.',
    from: 'From your account at',
    model: 'Model',
    compatible:
        'Other services with the same API work too. Enter their address.',
    invalidText: 'Enter this without spaces or special characters.',
    invalidAddress: 'Enter an address such as api.example.com/v1.',
    missing: 'This is missing.',
    replaceText: 'The key that is saved now is lost.',
    deleteText: 'What needs this key stops working. You can add a key again.',
    show: 'Show key',
    hide: 'Hide key',
    save: 'Save',
    cancel: 'Cancel',
    invalidKey: 'Paste the whole key, without spaces or line breaks.',
    gone: 'This has changed meanwhile. Look at the list again.',
    unreachable: 'We could not reach the server. Try again.',
    failed: 'Something went wrong. Try again.',
  ),
  sl(
    title: 'Ključi API',
    intro:
        'Ključi za storitve, s katerimi imate pogodbo. Strežnik jih šifrira in '
        'tukaj jih nihče ne more več prebrati. Gostje '
        'lahko plačujejo na spletu, ko imate ključ za spletna plačila in ima '
        'strežnik nastavljen javni naslov. Ko imate ključ za pomočnika, '
        'ga osebje lahko sprašuje, potem ko znova odpre Tavern. Druge ključe '
        'Tavern uporabi, ko so njihove funkcije pripravljene.',
    loading: 'Nalaganje',
    retry: 'Poskusi znova',
    aiLlm: 'Pomočnik UI',
    payments: 'Spletna plačila',
    posFiscal: 'Blagajna in davčni računi',
    email: 'E-pošta',
    sms: 'Sporočila SMS',
    none: 'Ni ključa',
    fixed: 'Nastavil ga je upravitelj strežnika in ga lahko spremeni samo tam',
    saved: 'Shranjen',
    ending: 'Konča se z',
    unreadable: 'Strežnik tega ključa ne more več prebrati. Vnesite ga znova.',
    noMasterKey:
        'Ključev še ni mogoče shraniti. Upravitelj strežnika mora najprej '
        'nastaviti REALM_MASTER_KEY.',
    add: 'Dodaj ključ',
    replace: 'Zamenjaj ključ',
    delete: 'Izbriši ključ',
    key: 'Ključ API',
    clientId: 'ID stranke (CID)',
    serverAddress: 'Naslov strežnika',
    businessId: 'ID poslovne enote',
    appClientId: 'ID odjemalca',
    clientSecret: 'Skrivnost odjemalca',
    paymentKey: 'Plačilni ključ (Payment key)',
    testAccount: 'To je testni račun. Pravi denar se ne premika.',
    from: 'Iz vašega računa pri ponudniku',
    model: 'Model',
    compatible:
        'Delujejo tudi druge storitve z enakim API-jem. Vnesite njihov naslov.',
    invalidText: 'Vnesite to brez presledkov in posebnih znakov.',
    invalidAddress: 'Vnesite naslov, na primer api.example.com/v1.',
    missing: 'To manjka.',
    replaceText: 'Zdaj shranjeni ključ bo izgubljen.',
    deleteText:
        'Kar potrebuje ta ključ, bo nehalo delovati. Ključ lahko znova dodate.',
    show: 'Pokaži ključ',
    hide: 'Skrij ključ',
    save: 'Shrani',
    cancel: 'Prekliči',
    invalidKey: 'Prilepite cel ključ, brez presledkov in prelomov vrstic.',
    gone: 'To se je medtem spremenilo. Znova poglejte seznam.',
    unreachable: 'Strežnik ni dosegljiv. Poskusite znova.',
    failed: 'Nekaj je šlo narobe. Poskusite znova.',
  );

  const IntegrationsStrings({
    required this.title,
    required this.intro,
    required this.loading,
    required this.retry,
    required this.aiLlm,
    required this.payments,
    required this.posFiscal,
    required this.email,
    required this.sms,
    required this.none,
    required this.fixed,
    required this.saved,
    required this.ending,
    required this.unreadable,
    required this.noMasterKey,
    required this.add,
    required this.replace,
    required this.delete,
    required this.key,
    required this.clientId,
    required this.serverAddress,
    required this.businessId,
    required this.appClientId,
    required this.clientSecret,
    required this.paymentKey,
    required this.testAccount,
    required this.from,
    required this.model,
    required this.compatible,
    required this.invalidText,
    required this.invalidAddress,
    required this.missing,
    required this.replaceText,
    required this.deleteText,
    required this.show,
    required this.hide,
    required this.save,
    required this.cancel,
    required this.invalidKey,
    required this.gone,
    required this.unreachable,
    required this.failed,
  });

  final String title;
  final String intro;
  final String loading;
  final String retry;
  final String aiLlm;
  final String payments;
  final String posFiscal;
  final String email;
  final String sms;
  final String none;
  final String fixed;
  final String saved;
  final String ending;
  final String unreadable;
  final String noMasterKey;
  final String add;
  final String replace;
  final String delete;
  final String key;
  final String clientId;
  final String serverAddress;
  final String businessId;
  final String appClientId;
  final String clientSecret;
  final String paymentKey;
  final String testAccount;
  final String from;
  final String model;
  final String compatible;
  final String invalidText;
  final String invalidAddress;
  final String missing;
  final String replaceText;
  final String deleteText;
  final String show;
  final String hide;
  final String save;
  final String cancel;
  final String invalidKey;
  final String gone;
  final String unreachable;
  final String failed;

  /// The texts in the language of the device, or in English.
  static IntegrationsStrings of(BuildContext context) =>
      values.asNameMap()[View.of(context)
          .platformDispatcher
          .locale
          .languageCode] ??
      en;

  /// What [provider] is for.
  String provider(IntegrationProvider provider) => switch (provider) {
    .aiLlm => aiLlm,
    .payments => payments,
    .posFiscal => posFiscal,
    .email => email,
    .sms => sms,
  };

  /// What admins may know about a key.
  String describe(IntegrationKeyStatus status) => [
    switch (status.source) {
      .unconfigured => none,
      .environment => fixed,
      .encryptedVault => '$saved ${_date(status.updatedAt)}',
    },
    if (status.keyHint case final hint?) '$ending ${hint.substring(3)}',
  ].join('\n');

  static String _date(DateTime? time) =>
      time?.toLocal().toIso8601String().substring(0, 10) ?? '';

  /// What to tell the admin about [error].
  String explain(ApiError error) => switch (error) {
    ApiError(fieldErrors: {'key': _}) => invalidKey,
    ApiError(fieldErrors: {'masterKey': _}) => noMasterKey,
    ApiError(code: .networkError || .serviceUnavailable) => unreachable,
    ApiError(code: .notFound || .conflict) => gone,
    _ => failed,
  };
}
