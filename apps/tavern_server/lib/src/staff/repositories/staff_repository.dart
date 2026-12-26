import 'package:postgres/postgres.dart';
import 'package:realm_auth/realm_auth.dart';
import 'package:realm_protocol/realm_protocol.dart';
import 'package:tavern_protocol/tavern_protocol.dart';

import '../../activity/staff_changes.dart';
import '../../db/uuid.dart';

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
    if (!isUuid(accountId)) {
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

  /// Changes the name of an account that exists, and notes in the activity log
  /// that the account [by] did it.
  Future<void> rename(
    TxSession tx,
    String accountId,
    String displayName, {
    required String by,
  }) async {
    final (name: before, role: _) = await _about(tx, accountId);
    await saveName(tx, accountId, displayName);
    if (displayName != before) {
      await noteChange(
        tx,
        .staffRenamed,
        ActivityChangeDto(name: displayName, oldName: before),
        by: by,
      );
    }
  }

  /// Notes in the activity log what the account [by] did. The invite itself is
  /// a secret, and not in there.
  static Future<void> noteAccountChange(
    TxSession tx,
    AccountChange change, {
    required String by,
    required String? accountId,
  }) async {
    if (accountId == null) {
      final rows = await tx.execute('SELECT idle_minutes FROM auth_settings');
      return await noteChange(
        tx,
        .idleLimitChanged,
        ActivityChangeDto(minutes: rows.single.single! as int),
        by: by,
      );
    }
    final (:name, :role) = await _about(tx, accountId);
    await noteChange(
      tx,
      switch (change) {
        .created => .staffAdded,
        .invitedAgain => .staffInvitedAgain,
        .roleChanged => .staffRoleChanged,
        .disabled => .staffDisabled,
        .enabled => .staffEnabled,
        .idleMinutesChanged => .idleLimitChanged,
      },
      ActivityChangeDto(
        name: name,
        role: change == .created || change == .roleChanged ? role : null,
      ),
      by: by,
    );
  }

  /// What the app calls an account that exists, and what it may do.
  static Future<({String name, AccountRole role})> _about(
    TxSession tx,
    String accountId,
  ) async {
    final rows = await tx.execute(
      Sql.named('''
SELECT coalesce(display_name::text, email), role
FROM accounts LEFT JOIN staff_profiles ON account_id = id
WHERE id = @account:uuid'''),
      parameters: {'account': accountId},
    );
    final [name, role] = rows.single;
    return (name: name! as String, role: AccountRole.fromName(role! as String));
  }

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
