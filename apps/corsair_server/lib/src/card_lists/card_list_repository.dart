import 'package:corsair_core/corsair_core.dart';
import 'package:corsair_protocol/corsair_protocol.dart';
import 'package:postgres/postgres.dart';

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

  /// How long an answer can be missing until its request may count again.
  static const _requestsKept = Duration(days: 180);

  /// Makes the steps of [request] once, and returns the lists after that.
  ///
  /// Returns `null`, and changes nothing, if the player would have too many
  /// different cards.
  Future<CardLists?> change(
    String accountId,
    ChangeCardListsRequest request,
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
    final isNew = await tx.execute(
      Sql.named('''
INSERT INTO card_list_requests (account_id, request_id)
VALUES (@account:uuid, @id)
ON CONFLICT DO NOTHING'''),
      parameters: {'account': accountId, 'id': request.id},
    );
    if (isNew.affectedRows == 0) {
      return lists;
    }
    final next = lists.plus(request.steps);
    if (next.counts.length > maxListedCards &&
        next.counts.length > lists.counts.length) {
      await tx.rollback();
      return null;
    }
    await tx.execute(
      Sql.named('''
DELETE FROM card_list_requests
WHERE account_id = @account:uuid AND made_at < now() - @kept:interval'''),
      parameters: {
        'account': accountId,
        'kept': Interval.duration(_requestsKept),
      },
    );

    final changed = {for (final step in request.steps) step.cardId};
    final kept = [
      for (final MapEntry(:key, :value) in next.counts.entries)
        if (changed.contains(key)) (cardId: key, counts: value),
    ];
    await tx.execute(
      Sql.named('''
DELETE FROM card_lists
WHERE account_id = @account:uuid AND card_id = ANY(@cards:_text)'''),
      parameters: {
        'account': accountId,
        'cards': [
          for (final cardId in changed)
            if (!next.counts.containsKey(cardId)) cardId,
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
        'cards': [for (final card in kept) card.cardId],
        'owned': [for (final card in kept) card.counts.owned],
        'wanted': [for (final card in kept) card.counts.wanted],
        'toBuy': [for (final card in kept) card.counts.toBuy],
      },
    );
    return next;
  });
}
