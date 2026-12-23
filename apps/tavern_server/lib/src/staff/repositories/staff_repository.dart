import 'package:postgres/postgres.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

/// Reads staff accounts together with their profiles, and writes the profiles.
///
/// It never reads credentials, only whether there is a password.
class StaffRepository(final Pool<void> _database) {
  /// Everyone, sorted by the name that the app shows.
  Future<List<StaffMemberDto>> list() async {
    final rows = await _database.execute(
      // Not the database's own order, which may put Č after Z.
      '$_select '
      'ORDER BY coalesce(display_name, email) COLLATE "und-x-icu", email',
    );
    return rows.map(_member).toList();
  }

  /// The person with this id, or `null`.
  Future<StaffMemberDto?> find(String accountId) async {
    if (!_uuid.hasMatch(accountId)) {
      return null;
    }
    final rows = await _database.execute(
      Sql.named('$_select WHERE id = @account:uuid'),
      parameters: {'account': accountId},
    );
    return rows.isEmpty ? null : _member(rows.single);
  }

  /// Stores the name of an account that exists, as part of a transaction.
  Future<void> saveName(TxSession tx, String accountId, String displayName) =>
      tx.execute(
        Sql.named('''
INSERT INTO staff_profiles (account_id, display_name)
VALUES (@account:uuid, @name)
ON CONFLICT (account_id) DO UPDATE SET display_name = excluded.display_name'''),
        parameters: {'account': accountId, 'name': displayName},
      );

  static final _uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

  static const _select = '''
SELECT id::text, display_name, email, role,
  CASE WHEN disabled_at IS NOT NULL THEN 'disabled'
    WHEN password_hash IS NULL THEN 'invited' ELSE 'active' END
FROM accounts LEFT JOIN staff_profiles ON account_id = id''';

  static StaffMemberDto _member(ResultRow row) => StaffMemberDto(
    accountId: row[0]! as String,
    displayName: row[1] as String?,
    email: row[2]! as String,
    role: AccountRole.fromName(row[3]! as String),
    status: StaffStatus.fromName(row[4]! as String),
  );
}
