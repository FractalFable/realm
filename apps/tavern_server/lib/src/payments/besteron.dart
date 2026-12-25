import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:realm_core/realm_core.dart';
import 'package:tavern_core/tavern_core.dart';

import 'payment_provider.dart';

/// Takes payments through Besteron's API, version 1.
///
/// It has two services: `gate` opens payments, and `passive` tells how they
/// are doing. Each has its own secret and its own tokens. Notifications are not
/// signed, so they are only a reason to ask `passive`.
class Besteron._(
  /// The address of a service, such as `gate`.
  final Uri Function(String service, String path) _address,

  /// Whether guests may be sent to this address to pay.
  final bool Function(Uri url) _isPaymentPage,
  final _Service _gate,
  final _Service _passive,
  final http.Client _http,
  final DateTime Function() _clock,
) implements PaymentProvider {
  /// Reads the [key] `besteron:<client ID>:<payment key>:<API key>`. With
  /// `besteron-test`, it uses the sandbox. Returns `null` for any other key.
  ///
  /// Tests run a [standIn] for both services on this computer.
  static Besteron? tryParse(
    String key, {
    required http.Client client,
    Uri? standIn,
    DateTime Function() clock = DateTime.now,
  }) => switch (ServiceKey.tryParse(key)) {
    ServiceKey(
      name: final name && ('besteron' || 'besteron-test'),
      parts: [final clientId, final paymentKey, final apiKey],
    ) =>
      Besteron._(
        standIn == null
            ? (service, path) => Uri.https(
                name == 'besteron'
                    ? '$service.besteron.com'
                    : '$service.snd.besteron.com',
                path,
              )
            : (service, path) => standIn.resolve('/$service$path'),
        standIn == null
            ? (url) =>
                  url.isScheme('https') && url.host.endsWith('.besteron.com')
            : (url) => url.origin == standIn.origin,
        _Service('gate', clientId, paymentKey),
        _Service('passive', clientId, apiKey),
        client,
        clock,
      ),
    _ => null,
  };

  static const _timeout = Duration(seconds: 15);

  @override
  Future<PaymentPage> open(PaymentOrder order) async {
    final language = order.languageCode.toUpperCase();
    var (status, json) = await _post(
      _gate,
      '/api/v1/payment-intents',
      _intent(order, language),
    );
    if (status == 400 && language != 'EN') {
      // Besteron does not say which languages its page has.
      (status, json) = await _post(
        _gate,
        '/api/v1/payment-intents',
        _intent(order, 'EN'),
      );
    }
    if (json
        case {
          'data': {
            'transactionId': final String transactionId,
            'redirectUrl': final String url,
          },
        }
        when status == 200 && transactionId.isNotEmpty) {
      final page = Uri.tryParse(url);
      // The guest types their card there.
      if (page != null && page.hasAuthority && _isPaymentPage(page)) {
        return (transactionId: transactionId.toLowerCase(), url: page);
      }
    }
    throw _refused(_gate, status);
  }

  Map<String, Object?> _intent(PaymentOrder order, String language) => {
    // Of its own for each language, because Besteron refuses a key that comes
    // with another request.
    'idempotencyKey': '${order.id}.$language',
    'transactionType': 'SALE',
    'totalAmount': _toBesteron(order.amount),
    'currencyCode': order.amount.currencyCode,
    'orderNumber': _orderNumber(order.id),
    'language': language,
    'paymentMethods': const ['CARD', 'APPLEPAY', 'GOOGLEPAY'],
    'description': order.description,
    'validityTime': order.validFor.inSeconds,
    'buyer': {'email': order.email},
    'items': [
      {
        'name': order.description,
        'type': 'ITEM',
        'amount': _toBesteron(order.amount),
        'count': 1,
      },
    ],
    'callback': {
      'returnUrl': '${order.returnUrl}',
      'notificationUrl': '${order.notificationUrl}',
    },
    // The guest comes back to Tavern instead, where the bill may have changed.
    'setting': const {'hideRepeat': true},
  };

  @override
  Future<ProviderPayment> check(String transactionId) async {
    final (status, json) = await _post(
      _passive,
      '/api/v1/payment-intents/${Uri.encodeComponent(transactionId)}',
    );
    if (json
        case {
          'transaction': {
            'transactionId': final String id,
            'status': final String state,
            'paymentIntent': {
              'orderNumber': final String orderNumber,
              'totalAmount': final int amount,
              'currencyCode': final String currency,
            },
          },
        }
        when status == 200 && id.toLowerCase() == transactionId.toLowerCase()) {
      return (
        orderId: _uuid(orderNumber),
        amount: _fromBesteron(amount, currency),
        status: switch (state) {
          'Completed' => OnlinePaymentStatus.paid,
          'Invalid' ||
          'Canceled' ||
          'Timeouted' ||
          'Error' ||
          'Closed' => OnlinePaymentStatus.failed,
          _ => OnlinePaymentStatus.pending, // Also a status that is new to us.
        },
      );
    }
    throw _refused(_passive, status);
  }

  /// Besteron counts in hundredths, whatever the currency is. Tavern's units
  /// are those of ISO 4217, so a currency without decimals needs two zeros.
  static int _toBesteron(Money money) => switch (money.decimalDigits) {
    2 => money.minorUnits,
    0 => money.minorUnits * 100,
    _ => throw const PaymentProviderException(
      'Unsupported currency.',
      problem: null,
    ),
  };

  static Money _fromBesteron(int amount, String currency) {
    try {
      final money = Money(minorUnits: amount, currencyCode: currency);
      if (money.decimalDigits == 2) {
        return money;
      }
      if (money.decimalDigits == 0 && amount % 100 == 0) {
        return Money(minorUnits: amount ~/ 100, currencyCode: currency);
      }
      // Money reports a bad currency this way.
      // ignore: avoid_catching_errors
    } on ArgumentError {
      // Explained below.
    }
    throw const PaymentProviderException('passive sent a strange amount.');
  }

  /// Letters and digits only.
  static String _orderNumber(String uuid) => uuid.replaceAll('-', '');

  static String _uuid(String orderNumber) =>
      orderNumber.toLowerCase().replaceFirstMapped(
        RegExp(r'^(.{8})(.{4})(.{4})(.{4})(.{12})$'),
        (m) => '${m[1]}-${m[2]}-${m[3]}-${m[4]}-${m[5]}',
      );

  /// Posts [body] with a token. Asks for a new token once if the service no
  /// longer accepts the one from before.
  Future<(int, Object?)> _post(
    _Service service,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    for (var isRetry = false; ; isRetry = true) {
      final token = await _token(service);
      final answer = await _send(
        service,
        path,
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json',
        },
        body: body == null ? null : jsonEncode(body),
      );
      if (answer.$1 != 401 || isRetry) {
        return answer;
      }
      service.token = null;
    }
  }

  Future<String> _token(_Service service) async {
    final now = _clock();
    if (service.token case (:final text, :final goodUntil)
        when now.isBefore(goodUntil)) {
      return text;
    }
    final (status, json) = await _send(
      service,
      '/api/v1/oauth2/token',
      body: {
        'grant_type': 'client_credentials',
        'client_id': service.clientId,
        'client_secret': service.secret,
      },
    );
    if (json
        case {
          'access_token': final String text,
          'expires_in': final int seconds,
        }
        when status == 200) {
      service.token = (
        text: text,
        goodUntil: now.add(Duration(seconds: seconds - 60)),
      );
      return text;
    }
    throw _refused(service, status);
  }

  Future<(int, Object?)> _send(
    _Service service,
    String path, {
    Map<String, String>? headers,
    Object? body,
  }) async {
    try {
      final response = await _http
          .post(
            _address(service.name, path),
            headers: {'accept': 'application/json', ...?headers},
            body: body,
          )
          .timeout(_timeout);
      Object? json;
      try {
        json = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        // An error page, or nothing. The status says enough.
      }
      return (response.statusCode, json);
    } on http.ClientException {
      throw _unreachable('${service.name} cannot be reached.');
    } on IOException {
      // Such as a certificate that is not valid, which http passes on as it is.
      throw _unreachable('${service.name} cannot be reached.');
    } on TimeoutException {
      throw _unreachable('${service.name} did not answer in time.');
    }
  }

  /// Without what the service said, which can quote the request.
  static PaymentProviderException _refused(_Service service, int status) =>
      PaymentProviderException(
        '${service.name} answered with $status.',
        problem: switch (status) {
          401 || 403 => .key,
          408 || 429 || >= 500 => .unavailable,
          _ => .failed,
        },
      );

  static PaymentProviderException _unreachable(String reason) =>
      PaymentProviderException(reason, problem: .unavailable);
}

class _Service(final String name, final String clientId, final String secret) {
  ({String text, DateTime goodUntil})? token;
}
