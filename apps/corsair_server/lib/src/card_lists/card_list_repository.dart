import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';

/// What happened to the changes of a player.
enum CardListOutcome {
  /// All of them are in place.
  saved,

  /// A card has other counts than the player saw. Nothing was changed.
  conflict,

  /// The player would have too many different cards. Nothing was changed.
  tooManyCards,
}

/// Stores the cards that players own, want, and plan to buy.
class CardListRepository(final Pool<void> _pool) {
  /// The lists of [accountId], by card number.
  Future<CardLists> load(String accountId) => _load(_pool, accountId);

  Future<CardLists> _load(Session session, String accountId) async {
    final rows = await session.execute(
      Sql.named('''
SELECT card_id, owned, wanted, to_buy
FROM card_lists
WHERE account_id = @account:uuid
ORDER BY card_id'''),
      parameters: {'account': accountId},
    );
    return CardLists({
      for (final row in rows)
        row[0]! as String: CardCounts(
          owned: row[1]! as int,
          wanted: row[2]! as int,
          toBuy: row[3]! as int,
        ),
    });
  }

  /// Makes all of [changes], or none, and returns the lists after that.
  Future<(CardListOutcome, CardLists)> change(
    String accountId,
    List<CardCountsChange> changes,
  ) => _pool.runTx((tx) async {
    // One at a time for each player. A row that is not there yet can't be
    // locked.
    await tx.execute(
      Sql.named(
        "SELECT pg_advisory_xact_lock(hashtext('corsair_lists:' || @account))",
      ),
      parameters: {'account': accountId},
    );
    final lists = await _load(tx, accountId);
    if (changes.any((change) {
      final current = lists[change.cardId];
      return current != change.before && current != change.after;
    })) {
      return (CardListOutcome.conflict, lists);
    }
    final next = lists.withCounts({
      for (final change in changes) change.cardId: change.after,
    });
    if (next.counts.length > maxListedCards &&
        next.counts.length > lists.counts.length) {
      return (CardListOutcome.tooManyCards, lists);
    }

    final kept = [
      for (final change in changes)
        if (!change.after.isEmpty) change,
    ];
    await tx.execute(
      Sql.named('''
DELETE FROM card_lists
WHERE account_id = @account:uuid AND card_id = ANY(@cards:_text)'''),
      parameters: {
        'account': accountId,
        'cards': [
          for (final change in changes)
            if (change.after.isEmpty) change.cardId,
        ],
      },
    );
    await tx.execute(
      Sql.named('''
INSERT INTO card_lists (account_id, card_id, owned, wanted, to_buy)
SELECT @account:uuid, card_id, owned, wanted, to_buy
FROM unnest(@cards:_text, @owned:_int4, @wanted:_int4, @toBuy:_int4)
  AS changed (card_id, owned, wanted, to_buy)
ON CONFLICT (account_id, card_id) DO UPDATE
SET owned = excluded.owned,
  wanted = excluded.wanted,
  to_buy = excluded.to_buy'''),
      parameters: {
        'account': accountId,
        'cards': [for (final change in kept) change.cardId],
        'owned': [for (final change in kept) change.after.owned],
        'wanted': [for (final change in kept) change.after.wanted],
        'toBuy': [for (final change in kept) change.after.toBuy],
      },
    );
    return (CardListOutcome.saved, next);
  });
}
