import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:tavern_core/tavern_core.dart';

import 'email_senders.dart';
import 'message_http.dart';
import 'message_sender.dart';

/// Sends text messages through Twilio.
class TwilioSms(
  final http.Client _client, {
  required final Uri _url,

  /// A phone number, a name, or the id of a messaging service.
  required final String _from,

  /// The country of phone numbers that do not say theirs.
  required final String _countryCode,
  required final String _account,
  required final String _token,
}) implements MessageSender {
  /// Errors that are only about this message: the number is not one, cannot be
  /// reached, is no mobile phone, or is in a country that the venue does not
  /// write to, its owner wants no messages, or the text is too long.
  static const _aboutMessage = {
    ...{'21211', '21408', '21610', '21612', '21614', '21617', '21635'},
  };

  @override
  Future<void> send(OutgoingMessage message) => postMessage(
    _client,
    _url,
    headers: {
      'authorization':
          'Basic ${base64.encode(utf8.encode('$_account:$_token'))}',
    },
    form: {
      'To': internationalPhone(message.to, countryCode: _countryCode),
      isTwilioService(_from) ? 'MessagingServiceSid' : 'From': _from,
      'Body': cheapSms(message.text),
    },
    explain: (_, code, reason) =>
        _aboutMessage.contains(code) ? MessageException(null, reason) : null,
  );
}

/// Sends text messages through Brevo.
class BrevoSms(
  final http.Client _client, {
  required final Uri _url,

  /// A name of up to 11 letters and digits, or a number.
  required final String _from,

  /// The country of phone numbers that do not say theirs.
  required final String _countryCode,
  required final String _key,
}) implements MessageSender {
  @override
  Future<void> send(OutgoingMessage message) {
    final text = cheapSms(message.text);
    return postMessage(
      _client,
      _url,
      headers: {'api-key': _key, 'accept': 'application/json'},
      json: {
        'sender': _from,
        'recipient': internationalPhone(message.to, countryCode: _countryCode),
        'content': text,
        'type': 'transactional',
        'unicodeEnabled': !isPlainSms(text),
      },
      explain: explainBrevo,
    );
  }
}

/// [text] without the marks on letters that would make it cost more: a single
/// `č` leaves room for only 70 characters in a message instead of 160.
String cheapSms(String text) {
  final plain = text.replaceAllMapped(
    RegExp('[${_plainLetters.keys.join()}]'),
    (match) => _plainLetters[match[0]]!,
  );
  // Another letter, such as a Greek or Cyrillic one, makes it cost more anyway.
  return isPlainSms(plain) ? plain : text;
}

/// Whether [text] has only the letters that every phone network knows.
bool isPlainSms(String text) => _gsm.hasMatch(text);

const _plainLetters = {
  ...{'č': 'c', 'ć': 'c', 'š': 's', 'ž': 'z', 'đ': 'd'},
  ...{'Č': 'C', 'Ć': 'C', 'Š': 'S', 'Ž': 'Z', 'Đ': 'D'},
  ...{'á': 'a', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ë': 'e', 'ê': 'e', 'ç': 'c'},
  ...{'’': "'", '‘': "'", '“': '"', '”': '"', '„': '"', '–': '-', '—': '-'},
  ...{'·': '-', '…': '...', '\u00a0': ' '},
};

/// The basic characters of GSM 03.38, and those that count twice.
final _gsm = RegExp(
  r'^[A-Za-z0-9 \r\n@£$¥èéùìòÇØøÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ!"#¤%&'
  "'"
  r'()*+,\-./:;<=>?¡ÄÖÑÜ§¿äöñüà^{}\\\[\]~|€]*$',
);
