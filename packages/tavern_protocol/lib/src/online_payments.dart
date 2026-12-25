import 'package:meta/meta.dart';
import 'package:realm_core/realm_core.dart';
import 'package:tavern_core/tavern_core.dart';

import 'json_fields.dart';
import 'orders.dart';

/// What the guests at a table still have to pay together, or one guest for a
/// takeaway order.
@immutable
class const GuestBillDto({
  required final Money total,

  /// What is left to pay of [total]. Nothing once the bill is closed.
  required final Money due,

  /// How the last payment on the website is doing, or `null` without any.
  final OnlinePaymentStatus? onlinePayment,

  /// Whether it is for a takeaway order, and so not for a table.
  final bool isTakeaway = false,
}) {
  /// Decodes a [GuestBillDto] from JSON.
  factory GuestBillDto.fromJson(Map<String, Object?> json) => GuestBillDto(
    total: Money.fromJson(field(json, 'total')),
    due: Money.fromJson(field(json, 'due')),
    onlinePayment: switch (field<String?>(json, 'onlinePayment')) {
      null => null,
      final name => OnlinePaymentStatus.fromName(name),
    },
    isTakeaway: field<bool?>(json, 'isTakeaway') ?? false,
  );

  /// Serializes this bill to JSON.
  Map<String, Object?> toJson() => {
    'total': total.toJson(),
    'due': due.toJson(),
    'onlinePayment': ?onlinePayment?.name,
    if (isTakeaway) 'isTakeaway': true,
  };

  @override
  bool operator ==(Object other) =>
      other is GuestBillDto &&
      other.total == total &&
      other.due == due &&
      other.onlinePayment == onlinePayment &&
      other.isTakeaway == isTakeaway;

  @override
  int get hashCode => Object.hash(total, due, onlinePayment, isTakeaway);

  @override
  String toString() => 'GuestBillDto(due $due, ${onlinePayment?.name})';
}

/// The bill of a guest's newest order, if there is one.
@immutable
class const MyBillDto(final GuestBillDto? bill) {
  /// Decodes a [MyBillDto] from JSON.
  factory MyBillDto.fromJson(Map<String, Object?> json) =>
      MyBillDto(switch (field<Map<String, Object?>?>(json, 'bill')) {
        null => null,
        final bill => GuestBillDto.fromJson(bill),
      });

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {'bill': ?bill?.toJson()};

  @override
  bool operator ==(Object other) => other is MyBillDto && other.bill == bill;

  @override
  int get hashCode => bill.hashCode;
}

/// Starts to pay everything that is due on the bill of the newest order.
@immutable
class StartOnlinePaymentRequest({
  required List<OrderToken> tokens,

  /// What the guest saw. The server refuses the payment if something else is
  /// due by now.
  required final Money amount,

  /// The provider insists on an address. The server passes it on and does not
  /// keep it.
  required final String email,

  /// The language for the payment page, such as `sl`.
  required final String languageCode,
}) {
  this {
    if (tokens.isEmpty || tokens.length > MyOrdersRequest.maxTokens) {
      throw ArgumentError.value(tokens.length, 'tokens', 'Out of range.');
    }
    if (amount.minorUnits < 1) {
      throw ArgumentError.value(amount, 'amount', 'Expected some money.');
    }
    if (normalizeEmail(email) != email) {
      throw ArgumentError('Expected a normalized address.', 'email');
    }
    if (!_language.hasMatch(languageCode)) {
      throw ArgumentError.value(
        languageCode,
        'languageCode',
        'Expected two letters.',
      );
    }
  }

  /// Decodes a [StartOnlinePaymentRequest] from JSON.
  factory StartOnlinePaymentRequest.fromJson(Map<String, Object?> json) =>
      StartOnlinePaymentRequest(
        tokens: listField(json, 'tokens', OrderToken.fromJson),
        amount: Money.fromJson(field(json, 'amount')),
        email: field(json, 'email'),
        languageCode: field(json, 'languageCode'),
      );

  static final RegExp _language = RegExp(r'^[a-z]{2}$');

  /// Show that the guest ordered something that is on the bill.
  final List<OrderToken> tokens = List.unmodifiable(tokens);

  /// Serializes this request to JSON.
  Map<String, Object?> toJson() => {
    'tokens': [for (final token in tokens) token.toJson()],
    'amount': amount.toJson(),
    'email': email,
    'languageCode': languageCode,
  };
}

/// Where the guest pays.
@immutable
class const StartedOnlinePaymentDto(
  /// The provider's payment page. The browser has to go there.
  final Uri redirectUrl,
) {
  /// Decodes a [StartedOnlinePaymentDto] from JSON.
  factory StartedOnlinePaymentDto.fromJson(Map<String, Object?> json) =>
      StartedOnlinePaymentDto(
        parseHttpUri(
          field(json, 'redirectUrl'),
          'redirectUrl',
          requireHttpsOutsideLoopback: true,
        ),
      );

  /// Serializes this to JSON.
  Map<String, Object?> toJson() => {'redirectUrl': '$redirectUrl'};
}
