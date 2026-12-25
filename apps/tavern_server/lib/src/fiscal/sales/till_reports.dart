import 'package:meta/meta.dart';

/// Where the days of the till start at midnight. The only till so far is in
/// Slovenia.
const tillTimeZone = 'Europe/Ljubljana';

/// A till that can say what it sold.
abstract interface class TillReports {
  /// Tells this till from others. It is the same after a new password, and it is
  /// no secret.
  String get tillId;

  /// What the till sold on [day], of which only the date counts. It is empty if
  /// the till is not ready yet, or if nothing was sold.
  ///
  /// Throws only a `FiscalException`.
  Future<TillDay> salesOn(DateTime day);
}

/// What a till sold on one day, in minor units of [currencyCode].
@immutable
class TillDay({
  required final String currencyCode,
  required List<TillArticleSales> articles,
  required List<TillPayments> payments,
  required List<TillHour> hours,
}) {
  /// What was sold, one for each article.
  final List<TillArticleSales> articles = List.unmodifiable(articles);

  /// How it was paid, one for each way to pay.
  final List<TillPayments> payments = List.unmodifiable(payments);

  /// When it was sold, one for each hour of the day with sales.
  final List<TillHour> hours = List.unmodifiable(hours);

  /// Whether the till knew something about everything.
  bool get isComplete =>
      articles.isNotEmpty && payments.isNotEmpty && hours.isNotEmpty;
}

/// How much of an article was sold.
typedef TillArticleSales = ({
  String articleId,
  String name,

  /// In thousandths, because some things are sold by weight.
  int thousandths,
  int net,
  int gross,
});

/// What was paid in one way.
typedef TillPayments = ({String methodId, String name, int gross});

/// What was sold in one hour of the day: 18 is from 18:00 to 19:00.
typedef TillHour = ({int hour, int receipts, int gross});
