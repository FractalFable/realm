import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';

import '../db/uuid.dart';

/// Stored deck paired with its owning account ID.
typedef OwnedDeck = ({String ownerAccountId, SavedDeckDto deck});

/// Persistence layer for cloud-saved player decks.
class DeckRepository(final Pool<void> _pool) {
  /// Lists all decks owned by [ownerAccountId], newest first.
  Future<List<SavedDeckDto>> listByOwner(String ownerAccountId) async {
    if (!isUuid(ownerAccountId)) {
      return const [];
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT id::text, name, leader_card_id, main_deck_jsonb, is_valid, updated_at
FROM decks
WHERE owner_account_id = @owner:uuid
ORDER BY updated_at DESC, id ASC'''),
      parameters: {'owner': ownerAccountId},
    );
    return [for (final row in rows) _fromRow(row)];
  }

  /// Finds a deck and its owner by [deckId], or `null` if not found.
  Future<OwnedDeck?> findById(String deckId) async {
    if (!isUuid(deckId)) {
      return null;
    }
    final rows = await _pool.execute(
      Sql.named('''
SELECT id::text, name, leader_card_id, main_deck_jsonb, is_valid, updated_at,
  owner_account_id::text
FROM decks
WHERE id = @id:uuid'''),
      parameters: {'id': deckId},
    );
    if (rows.isEmpty) {
      return null;
    }
    final row = rows.single;
    return (ownerAccountId: row[6]! as String, deck: _fromRow(row));
  }

  /// Inserts a new deck owned by [ownerAccountId].
  Future<SavedDeckDto> create({
    required String ownerAccountId,
    required String name,
    required String leaderId,
    required List<DeckEntry> mainDeck,
    required bool isValid,
    required DateTime now,
  }) async {
    final rows = await _pool.execute(
      Sql.named(
        '''
INSERT INTO decks (
  owner_account_id, name, leader_card_id, main_deck_jsonb, is_valid, updated_at
)
VALUES (
  @owner:uuid, @name, @leaderId, @mainDeck:jsonb, @isValid:boolean, @now:timestamptz
)
RETURNING id::text, name, leader_card_id, main_deck_jsonb, is_valid, updated_at''',
      ),
      parameters: {
        'owner': ownerAccountId,
        'name': name,
        'leaderId': leaderId,
        'mainDeck': [for (final e in mainDeck) e.toJson()],
        'isValid': isValid,
        'now': now,
      },
    );
    return _fromRow(rows.single);
  }

  /// Updates an existing deck if and only if owned by [ownerAccountId].
  Future<SavedDeckDto?> update({
    required String id,
    required String ownerAccountId,
    required String name,
    required String leaderId,
    required List<DeckEntry> mainDeck,
    required bool isValid,
    required DateTime now,
  }) async {
    if (!isUuid(id) || !isUuid(ownerAccountId)) {
      return null;
    }
    final rows = await _pool.execute(
      Sql.named(
        '''
UPDATE decks
SET name = @name,
  leader_card_id = @leaderId,
  main_deck_jsonb = @mainDeck:jsonb,
  is_valid = @isValid:boolean,
  updated_at = @now:timestamptz
WHERE id = @id:uuid AND owner_account_id = @owner:uuid
RETURNING id::text, name, leader_card_id, main_deck_jsonb, is_valid, updated_at''',
      ),
      parameters: {
        'id': id,
        'owner': ownerAccountId,
        'name': name,
        'leaderId': leaderId,
        'mainDeck': [for (final e in mainDeck) e.toJson()],
        'isValid': isValid,
        'now': now,
      },
    );
    return rows.isEmpty ? null : _fromRow(rows.single);
  }

  /// Deletes a deck if and only if owned by [ownerAccountId].
  Future<bool> delete({
    required String id,
    required String ownerAccountId,
  }) async {
    if (!isUuid(id) || !isUuid(ownerAccountId)) {
      return false;
    }
    final result = await _pool.execute(
      Sql.named('''
DELETE FROM decks
WHERE id = @id:uuid AND owner_account_id = @owner:uuid'''),
      parameters: {'id': id, 'owner': ownerAccountId},
    );
    return result.affectedRows == 1;
  }
}

SavedDeckDto _fromRow(ResultRow row) {
  final rawMain = row[3]! as List<Object?>;
  return SavedDeckDto(
    id: row[0]! as String,
    name: row[1]! as String,
    leaderId: row[2]! as String,
    mainDeck: [
      for (final item in rawMain)
        DeckEntry.fromJson(Map<String, Object?>.from(item! as Map)),
    ],
    isValid: row[4]! as bool,
    updatedAt: (row[5]! as DateTime).toUtc(),
  );
}
