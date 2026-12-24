import 'package:meta/meta.dart';

/// The venue's till, which makes fiscal receipts for what Tavern sold.
///
/// Every method throws only a [FiscalException].
abstract interface class PosFiscalProvider {
  /// What the till can sell.
  Future<List<TillEntry>> articles();

  /// The ways to pay that the till knows.
  Future<List<TillEntry>> paymentMethods();

  /// Puts a paid [sale] into the till, and gives the till's id for it.
  ///
  /// Tills do not notice when the same sale arrives twice. So call this again
  /// only after a [FiscalUnavailable], [FiscalAccessDenied] or [FiscalRefused],
  /// which all mean that the till did not take it.
  Future<String> createSale(FiscalSale sale);

  /// The tax codes of the sale [tillId], or `null` if it does not have both yet.
  Future<FiscalCodes?> codesOf(String tillId);

  /// Asks the till to confirm the sale [tillId] with the tax office. Asking
  /// again for the same sale is harmless.
  Future<void> confirm(String tillId);
}

/// Something that the till has under an id: an article, or a way to pay.
@immutable
class const TillEntry({required final String id, required final String name}) {
  @override
  bool operator ==(Object other) =>
      other is TillEntry && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'TillEntry($id, $name)';
}

/// A paid bill, in the till's own ids and in minor units of its currency.
@immutable
class FiscalSale({
  /// What staff see in the till, such as the table.
  required final String name,

  /// Says which bill this is, so that staff can find it in the till.
  required final String reference,
  required final String currencyCode,
  required List<FiscalLine> lines,
  required List<FiscalPayment> payments,
}) {
  this {
    if (lines.isEmpty ||
        total != payments.fold(0, (sum, p) => sum + p.amount)) {
      throw ArgumentError('The payments must add up to the price.');
    }
  }

  final List<FiscalLine> lines = List.unmodifiable(lines);
  final List<FiscalPayment> payments = List.unmodifiable(payments);

  /// The price of all [lines].
  int get total => lines.fold(0, (sum, line) => sum + line.total);
}

/// Some of one article.
typedef FiscalLine = ({String articleId, int quantity, int unitPrice});

/// The price of a [FiscalLine].
extension FiscalLineTotal on FiscalLine {
  int get total => quantity * unitPrice;
}

/// What was paid in one way.
typedef FiscalPayment = ({String methodId, int amount});

/// The codes that the law wants on a receipt.
typedef FiscalCodes = ({
  /// The issuer's code, which is ZOI in Slovenia.
  String issuer,

  /// The tax office's code, which is EOR in Slovenia.
  String office,
});

/// Why the till did not do what it was asked to.
///
/// [detail] is what the till said, if anything. It never has credentials in it.
@immutable
sealed class const FiscalException([final String? detail])
    implements Exception {
  @override
  String toString() => 'FiscalException(${detail ?? ''})';
}

/// The till could not be reached or is busy. It did not do anything.
final class const FiscalUnavailable([super.detail]) extends FiscalException;

/// The venue's key is missing, damaged, or not accepted.
final class const FiscalAccessDenied([super.detail]) extends FiscalException;

/// The till understood and said no, so trying the same again is no use.
final class const FiscalRefused([super.detail]) extends FiscalException;

/// Nobody knows whether the till did it: the answer got lost or made no sense.
final class const FiscalUnclear([super.detail]) extends FiscalException;
