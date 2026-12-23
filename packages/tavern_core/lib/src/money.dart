import 'package:meta/meta.dart';

/// Monetary amount represented strictly in integer minor units (e.g. cents)
/// paired with a 3-letter uppercase ISO 4217 [currencyCode].
@immutable
class Money({
  required final int minorUnits,
  required final String currencyCode,
}) {
  this {
    if (!_iso4217Pattern.hasMatch(currencyCode)) {
      throw ArgumentError.value(
        currencyCode,
        'currencyCode',
        'Must be a 3-letter uppercase ISO 4217 currency code.',
      );
    }
  }

  /// Decodes and validates a [Money] value from JSON.
  factory Money.fromJson(Map<String, Object?> json) {
    final minorUnits = switch (json['minorUnits']) {
      final int value => value,
      final other => throw ArgumentError.value(
        other,
        'minorUnits',
        'Expected an integer minorUnits value.',
      ),
    };
    final currencyCode = switch (json['currencyCode']) {
      final String value => value,
      final other => throw ArgumentError.value(
        other,
        'currencyCode',
        'Expected an ISO 4217 currencyCode string.',
      ),
    };

    return Money(minorUnits: minorUnits, currencyCode: currencyCode);
  }

  /// Reads an amount that a person typed, such as `3.80`, `3,8` or `3`, or
  /// returns `null` if it is anything else. More decimal places than the
  /// currency has are refused, because `1.200` could also mean 1200.
  static Money? tryParse(String text, {required String currencyCode}) {
    final digits = Money(
      minorUnits: 0,
      currencyCode: currencyCode,
    ).decimalDigits;
    final match = _typedAmount.firstMatch(text.trim());
    final decimals = match?[2] ?? '';
    if (match == null || decimals.length > digits) {
      return null;
    }
    return Money(
      minorUnits: int.parse('${match[1]}${decimals.padRight(digits, '0')}'),
      currencyCode: currencyCode,
    );
  }

  // Few enough digits to stay exact in a browser.
  static final RegExp _typedAmount = RegExp(r'^(\d{1,10})(?:[.,](\d{1,4}))?$');

  static final RegExp _iso4217Pattern = RegExp(r'^[A-Z]{3}$');

  /// Whether [code] is a currency that people pay with, by ISO 4217. The other
  /// checks accept any three letters, so that old data stays readable.
  static bool isCurrency(String code) => _currencies.contains(code);

  static final Set<String> _currencies = {
    ...'AED AFN ALL AMD AOA ARS AUD AWG AZN BAM BBD BDT BHD BIF BMD BND BOB '
            'BRL BSD BTN BWP BYN BZD CAD CDF CHF CLP CNY COP CRC CUP CVE CZK DJF '
            'DKK DOP DZD EGP ERN ETB EUR FJD FKP GBP GEL GHS GIP GMD GNF GTQ GYD '
            'HKD HNL HTG HUF IDR ILS INR IQD IRR ISK JMD JOD JPY KES KGS KHR KMF '
            'KPW KRW KWD KYD KZT LAK LBP LKR LRD LSL LYD MAD MDL MGA MKD MMK MNT '
            'MOP MRU MUR MVR MWK MXN MYR MZN NAD NGN NIO NOK NPR NZD OMR PAB PEN '
            'PGK PHP PKR PLN PYG QAR RON RSD RUB RWF SAR SBD SCR SDG SEK SGD SHP '
            'SLE SOS SRD SSP STN SVC SYP SZL THB TJS TMT TND TOP TRY TTD TWD TZS '
            'UAH UGX USD UYU UZS VED VES VND VUV WST XAF XCD XCG XOF XPF YER ZAR '
            'ZMW ZWG'
        .split(' '),
  };

  static const _withoutMinorUnit = {
    'BIF', 'CLP', 'DJF', 'GNF', 'ISK', 'JPY', 'KMF', 'KRW', 'PYG', //
    'RWF', 'UGX', 'UYI', 'VND', 'VUV', 'XAF', 'XOF', 'XPF',
  };
  static const _withThreeDigits = {
    'BHD', 'IQD', 'JOD', 'KWD', 'LYD', 'OMR', 'TND', //
  };

  static const _withFourDigits = {'CLF', 'UYW'};

  /// Decimal places of this currency in ISO 4217, so `minorUnits` of 380 is
  /// 3.80 EUR but 380 JPY. Display libraries often round differently (they show
  /// RSD without decimals), so never take the divisor from them.
  int get decimalDigits => switch (currencyCode) {
    _ when _withoutMinorUnit.contains(currencyCode) => 0,
    _ when _withThreeDigits.contains(currencyCode) => 3,
    _ when _withFourDigits.contains(currencyCode) => 4,
    _ => 2,
  };

  /// This amount without the currency, such as `3.80`. [tryParse] reads it.
  String get decimalText {
    final digits = decimalDigits;
    final text = minorUnits.abs().toString().padLeft(digits + 1, '0');
    final split = text.length - digits;
    final sign = minorUnits < 0 ? '-' : '';
    return digits == 0
        ? '$sign$text'
        : '$sign${text.substring(0, split)}.${text.substring(split)}';
  }

  /// Adds two [Money] amounts of the same currency.
  Money operator +(Money other) {
    _requireSameCurrency(other);
    return Money(
      minorUnits: minorUnits + other.minorUnits,
      currencyCode: currencyCode,
    );
  }

  /// Subtracts [other] from this amount in the same currency.
  Money operator -(Money other) {
    _requireSameCurrency(other);
    return Money(
      minorUnits: minorUnits - other.minorUnits,
      currencyCode: currencyCode,
    );
  }

  void _requireSameCurrency(Money other) {
    if (other.currencyCode != currencyCode) {
      throw ArgumentError.value(
        other.currencyCode,
        'currencyCode',
        'Currency mismatch: expected $currencyCode, got ${other.currencyCode}.',
      );
    }
  }

  /// Serializes this monetary amount to JSON.
  Map<String, Object?> toJson() => {
    'minorUnits': minorUnits,
    'currencyCode': currencyCode,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Money &&
          other.minorUnits == minorUnits &&
          other.currencyCode == currencyCode;

  @override
  int get hashCode => Object.hash(minorUnits, currencyCode);

  @override
  String toString() => 'Money($minorUnits $currencyCode)';
}
