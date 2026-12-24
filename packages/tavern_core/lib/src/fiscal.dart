/// How far a bill's fiscal receipt is. The names are on the wire
/// and in the database.
enum FiscalStatus {
  /// The till has heard nothing.
  queued,

  /// The till may have heard. Only staff can say whether it has the sale.
  sending,

  /// The till has the sale, and tax confirmation is still to come.
  created,

  /// Staff have to do something.
  stopped,

  /// The receipt is complete.
  issued,

  /// Staff made the receipt without Tavern.
  byHand;

  /// Parses the FiscalStatus called [name], or throws an [ArgumentError].
  static FiscalStatus fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'name', 'Unknown FiscalStatus.'));
}

/// Why a receipt is late, or what staff have to do. The names are on
/// the wire and in the database.
enum FiscalProblem {
  /// The key for the till is missing or not accepted.
  credentials,

  /// The till is out of reach or busy.
  unavailable,

  /// The till has the sale, but the tax office has not confirmed it.
  unconfirmed,

  /// The till's articles for some items are not known.
  articles,

  /// Some of it or all was paid online, and what the till calls that is not
  /// known.
  mixedPayment,

  /// The till said no.
  refused,

  /// Nobody knows whether the till has the sale.
  unclear;

  /// Parses the FiscalProblem called [name], or throws an [ArgumentError].
  static FiscalProblem fromName(String name) =>
      values.asNameMap()[name] ??
      (throw ArgumentError.value(name, 'name', 'Unknown FiscalProblem.'));
}
