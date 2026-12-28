import 'package:realm_core/realm_core.dart' show normalizeEmail;

import 'reservation_rules.dart';

/// How the venue can write to a guest who is not in the app.
enum MessageChannel {
  /// An email.
  email,

  /// A text message to a phone.
  sms;

  /// Parses a [MessageChannel] from its [name].
  static MessageChannel fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'channel', 'Unknown MessageChannel.'));
}

/// How far a message to a guest has come.
enum MessageState {
  /// The server still tries to send it.
  waiting,

  /// The service that delivers it has taken it. Nobody knows whether the guest
  /// has seen it.
  sent,

  /// The guest may not have got it.
  failed;

  /// Parses a [MessageState] from its [name].
  static MessageState fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'state', 'Unknown MessageState.'));
}

/// [input] as the address of a guest is stored, or `null` if no email can go
/// there. Stricter than [normalizeEmail], because this goes to a service that
/// could take `a,b@example.com` for two.
String? normalizeGuestEmail(String input) {
  final email = normalizeEmail(input);
  return email != null && _email.hasMatch(email) ? email : null;
}

final _email = RegExp(
  r"^[a-z0-9.!#$%&'*+/=?^_`{|}~-]+@[a-z0-9-]+(\.[a-z0-9-]+)+$",
);

/// [input] as the country code of a phone number is stored, such as `386`, or
/// `null` if it is none. People can type `+386` or `00386`.
String? normalizeCountryCode(String input) {
  final code = input.trim().replaceFirst(RegExp(r'^(\+|00)'), '');
  return RegExp(r'^[1-9][0-9]{0,2}$').hasMatch(code) ? code : null;
}

/// Whether text messages can come from [sender]: a name of up to 11 letters,
/// digits and spaces that is not only a number, or a phone number.
bool isSmsSender(String sender) =>
    RegExp(r'^((?=.*[A-Za-z])[A-Za-z0-9 ]{1,11}|\+?[0-9]{3,15})$')
        .hasMatch(sender);

/// Whether [id] is the id of an account at Twilio, and not of an API key.
bool isTwilioAccount(String id) => RegExp(r'^AC[0-9a-fA-F]{32}$').hasMatch(id);

/// Whether [id] is the id of a messaging service at Twilio, which can send
/// instead of a name or a number.
bool isTwilioService(String id) => RegExp(r'^MG[0-9a-fA-F]{32}$').hasMatch(id);

/// What people dial first within a country, and leave out behind its code, where
/// that is not a zero.
final _dialedFirst = {
  '1': RegExp(r'^1(?=[0-9]{10}$)'),
  '7': RegExp(r'^8(?=[0-9]{10}$)'),
  '36': RegExp('^06'),
  '370': RegExp('^[08]'),
  '375': RegExp('^80'),
  // The zero is part of the number.
  for (final code in ['39', '225', '229', '242']) code: RegExp('^(?!)'),
};

/// [phone] as [normalizePhone] stores it, with the country in front, such as
/// `+15550100123`. A number without one is from the country with this
/// [countryCode].
String internationalPhone(String phone, {required String countryCode}) {
  final number = phone.replaceFirst(RegExp('^00'), '+');
  final home = '+$countryCode';
  if (number.startsWith('+') && !number.startsWith(home)) {
    return number;
  }
  // People also write `+386 (0)31`.
  final national = number.startsWith(home)
      ? number.substring(home.length)
      : number;
  final first = _dialedFirst[countryCode] ?? RegExp('^0');
  return '$home${national.replaceFirst(first, '')}';
}
