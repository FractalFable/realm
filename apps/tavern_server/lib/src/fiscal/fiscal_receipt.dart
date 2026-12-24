import 'package:tavern_core/tavern_core.dart';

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
