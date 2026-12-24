import 'dart:convert';

import '../pos_fiscal_provider.dart';
import 'eblagajna_client.dart';

/// Makes fiscal receipts with eBlagajna, a Slovenian cloud till that confirms
/// them with the tax office.
///
/// Its API description is at `api.eblagajna.com/v1/swagger.json`. It has no test
/// system: every sale that goes there is real.
class EblagajnaProvider(final EblagajnaClient _client)
    implements PosFiscalProvider {
  @override
  Future<List<TillEntry>> articles() async => [
    for (final row in await _client.list('articles'))
      // Sent as a yes or no, or as a number.
      if (!const [false, 0, '0'].contains(row['enabled']))
        ?_entry(row, id: 'id', name: 'name'),
  ];

  @override
  Future<List<TillEntry>> paymentMethods() async => [
    for (final row in await _client.list('payment_methods'))
      ?_entry(row, id: 'payment_method_id', name: 'name'),
  ];

  @override
  Future<String> createSale(FiscalSale sale) async {
    if (sale.currencyCode != 'EUR') {
      throw const FiscalRefused('eBlagajna only takes euros.');
    }
    final json = await _client.post(
      ['orders'],
      {
        'name': sale.name,
        'comment': sale.reference,
        'price': _decimal(sale.total),
        // Guests have a right to a receipt on paper, so the till prints it.
        'print': true,
        'articles': [
          for (final line in sale.lines)
            {
              'article_id': _number(line.articleId),
              'quantity': line.quantity,
              'price': _decimal(line.unitPrice),
              'price_sum': _decimal(line.total),
            },
        ],
        // With these, the till closes the sale at once.
        'payments': [
          for (final payment in sale.payments)
            {
              'payment_id': _number(payment.methodId),
              'price': _decimal(payment.amount),
            },
        ],
      },
    );
    final id = switch (json) {
      {'results': [{'id': final id}, ...]} || {'id': final id} => _text(id),
      _ => null,
    };
    if (id == null || id.length > 100) {
      throw const FiscalUnclear('The till gave no id for the sale.');
    }
    return id;
  }

  @override
  Future<FiscalCodes?> codesOf(String tillId) async {
    final Object? json;
    try {
      json = await _client.get(['invoice', tillId]);
    } on FiscalRefused {
      // The till takes a moment until it knows a new sale.
      return null;
    }
    if (_only(json) case {'additional': {'zoi': final zoi, 'eor': final eor}}) {
      if ((_text(zoi), _text(eor)) case (final issuer?, final office?)) {
        if (issuer.length > 100 || office.length > 100) {
          throw const FiscalUnavailable('These are not tax codes.');
        }
        return (issuer: issuer, office: office);
      }
    }
    return null;
  }

  @override
  Future<void> confirm(String tillId) async {
    final Object? json;
    try {
      json = await _client.post(['invoice', tillId]);
    } on FiscalUnclear catch (e) {
      throw FiscalUnavailable(e.detail);
    }
    // It answers that all is well, and has the error in there.
    for (final part in [json, _only(json)]) {
      if (part case {'error': final Object error}) {
        final text = error is String ? error : jsonEncode(error);
        if (const ['', 'false', '0', '[]', '{}'].contains(text.trim())) {
          continue;
        }
        throw FiscalRefused(EblagajnaClient.shortLine(text));
      }
    }
  }

  /// The single thing in [json], which may be in a list of results.
  static Object? _only(Object? json) => switch (json) {
    {'results': [final Object only, ...]} => only,
    {'results': final Map<String, Object?> only} => only,
    _ => json,
  };

  static TillEntry? _entry(
    Map<String, Object?> row, {
    required String id,
    required String name,
  }) => switch ((_text(row[id]), _text(row[name]))) {
    (final id?, final name?) => TillEntry(id: id, name: name),
    _ => null,
  };

  /// Ids and codes come as text or as a number.
  static String? _text(Object? value) => switch (value) {
    String() || int() when '$value'.trim().isNotEmpty => '$value'.trim(),
    _ => null,
  };

  static int _number(String id) =>
      int.tryParse(id) ??
      (throw const FiscalRefused('This is not an id of eBlagajna.'));

  /// eBlagajna wants a decimal number of euros. The nearest double always prints with the right
  /// cents, so nothing is lost on the way.
  static num _decimal(int minorUnits) => minorUnits / 100;
}
