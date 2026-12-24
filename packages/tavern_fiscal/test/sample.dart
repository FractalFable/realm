import 'package:tavern_core/tavern_core.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// A receipt over 12.50 euros for the bill [id].
FiscalReceiptDto sampleReceipt(
  String id, {
  FiscalStatus status = .stopped,
  FiscalProblem? problem,
  String? detail,
}) => FiscalReceiptDto(
  billId: id,
  version: 7,
  tableName: 'Terrace $id',
  total: Money(minorUnits: 1250, currencyCode: 'EUR'),
  closedAt: DateTime(2026, 12, 24, 18, 5),
  status: status,
  problem: problem,
  detail: detail,
);
