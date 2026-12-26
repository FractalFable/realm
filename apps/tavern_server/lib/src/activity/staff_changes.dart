import 'package:postgres/postgres.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Notes for the activity log that the account [by] did [kind], as part of the
/// transaction that does it.
///
/// Every admin can read it, so never put a password, a key, a code or another
/// secret into [change].
Future<void> noteChange(
  TxSession tx,
  ActivityKind kind,
  ActivityChangeDto change, {
  required String by,
}) => tx.execute(
  Sql.named('''
INSERT INTO staff_changes (kind, details, account_id)
VALUES (@kind:text, @details:jsonb, @by:uuid)'''),
  parameters: {'kind': kind.name, 'details': change.toJson(), 'by': by},
);
