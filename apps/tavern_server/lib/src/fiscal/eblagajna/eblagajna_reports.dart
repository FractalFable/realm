import '../pos_fiscal_provider.dart';
import '../sales/till_reports.dart';
import 'eblagajna_client.dart';

/// Reads eBlagajna's sales reports. They add up everything between two dates, so
/// each day is asked for by itself. The current day is empty until it is over.
class EblagajnaReports(final EblagajnaClient _client) implements TillReports {
  @override
  String get tillId => _client.business;

  @override
  Future<TillDay> salesOn(DateTime day) async {
    final articles = <String, TillArticleSales>{};
    for (final row in await _rows('article', day, ['article_name', 'qty'])) {
      final id = _id(row, 'article_id', 'article_name');
      // An article has one row for each tax rate and group.
      final before = articles[id];
      articles[id] = (
        articleId: id,
        name: _name(row, 'article_name'),
        thousandths: (before?.thousandths ?? 0) + _number(row, 'qty', 1000),
        net: (before?.net ?? 0) + _number(row, 'neto', 100),
        gross: (before?.gross ?? 0) + _number(row, 'bruto', 100),
      );
    }
    final payments = <String, TillPayments>{};
    for (final row in await _rows('payment', day, ['payment_name'])) {
      final id = _id(row, 'payment_id', 'payment_name');
      payments[id] = (
        methodId: id,
        name: _name(row, 'payment_name'),
        gross: (payments[id]?.gross ?? 0) + _number(row, 'bruto', 100),
      );
    }
    final hours = <int, TillHour>{};
    for (final row in await _rows('time', day, ['hour_range'])) {
      final hour = _hour(row);
      hours[hour] = (
        hour: hour,
        receipts: (hours[hour]?.receipts ?? 0) + _number(row, 'count', 1),
        gross: (hours[hour]?.gross ?? 0) + _number(row, 'bruto', 100),
      );
    }
    return TillDay(
      currencyCode: 'EUR',
      articles: [...articles.values],
      payments: [...payments.values],
      hours: [...hours.values],
    );
  }

  /// The rows of a report, without those that lack one of [every], because
  /// they add up the others.
  Future<Iterable<Map<String, Object?>>> _rows(
    String report,
    DateTime day,
    List<String> every,
  ) async {
    final date = day.toIso8601String().substring(0, 10);
    final json = await _client.get(
      ['instant_reports', report],
      {'from_date': date, 'to_date': date},
    );
    if (json case {'results': final List<Object?> results}) {
      // As far as known, a report is whole. A part of it must not count as one.
      if (json case {'next': final next?} when next != '') {
        throw _unreadable(report);
      }
      final all = [
        for (final row in results)
          if (row is Map<String, Object?>) row else throw _unreadable(report),
      ];
      final rows = all.where(
        (row) => every.every((name) => '${row[name] ?? ''}'.trim().isNotEmpty),
      );
      // Only totals, although something was sold: the till must have changed its
      // report, and the day would look as if the venue was closed.
      if (rows.isEmpty &&
          all.any(
            (row) =>
                !row.containsKey('bruto') ||
                (row['bruto'] != null && _number(row, 'bruto', 100) != 0),
          )) {
        throw _unreadable(report);
      }
      return rows;
    }
    throw FiscalUnavailable('The report "$report" is not a list.');
  }

  /// What the till calls something, or its [name] if it has no [id].
  static String _id(Map<String, Object?> row, String id, String name) {
    final text = '${row[id] ?? ''}'.trim();
    final value = text.isEmpty ? '${row[name]}'.trim() : text;
    return String.fromCharCodes(value.runes.take(64));
  }

  static String _name(Map<String, Object?> row, String name) =>
      EblagajnaClient.shortLine('${row[name] ?? ''}') ?? '?';

  /// A number that comes as such or as text, in steps of one [scale]th.
  static int _number(Map<String, Object?> row, String name, int scale) {
    final value = switch (row[name]) {
      final num value => value,
      final String text => num.tryParse(text.trim().replaceAll(',', '.')),
      _ => null,
    };
    // Far more than a venue sells, and still exact.
    if (value == null || !(value.abs() < 1e10)) {
      throw _unreadable(name);
    }
    return (value * scale).round();
  }

  /// The 7 in `07 - 08`.
  static int _hour(Map<String, Object?> row) {
    final start = RegExp(r'^\s*(\d{1,2})\b').firstMatch('${row['hour_range']}');
    final hour = int.tryParse(start?[1] ?? '');
    return hour != null && hour < 24 ? hour : throw _unreadable('hour_range');
  }

  /// Rather no day than a wrong one.
  static FiscalUnavailable _unreadable(String name) =>
      FiscalUnavailable('A report has an unreadable "$name".');
}
