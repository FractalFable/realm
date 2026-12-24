/// How far a bill's fiscal receipt is. The names are in the database.
enum FiscalStatus {
  /// The till has heard nothing.
  queued,

  /// The till may have heard. Only staff can say whether it has the sale.
  sending,

  /// The till has the sale, and tax confirmation is still to come.
  created,

  /// Staff have to do something.
  stopped,
  issued,

  /// Staff made the receipt without Tavern.
  byHand,
}

/// Why a receipt is late, or what staff have to do. The names are in the
/// database.
enum FiscalProblem {
  /// The key for the till is missing or not accepted.
  credentials,

  /// The till is out of reach or busy.
  unavailable,

  /// The till has the sale, but the tax office has not confirmed it.
  unconfirmed,

  /// The till's articles for some items are not known.
  articles,

  /// Part of the bill was paid online.
  mixedPayment,

  /// The till said no.
  refused,

  /// Nobody knows whether the till has the sale.
  unclear,
}

/// A receipt that one worker has for a while.
typedef ClaimedReceipt = ({
  String billId,
  FiscalStatus status,

  /// How often this step has been tried, with this time.
  int attempts,

  /// The till's id of the sale, once it has one.
  String? tillId,

  /// Until when nobody else works on it. It also tells this worker's steps from
  /// those of the next one.
  DateTime leasedUntil,
});
