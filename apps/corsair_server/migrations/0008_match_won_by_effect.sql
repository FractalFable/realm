-- A card can say that its player wins the match.
ALTER TABLE matches
  DROP CONSTRAINT matches_end_reason_check,
  ADD CONSTRAINT matches_end_reason_check CHECK (
    end_reason IN (
      'zeroLifeDamage', 'deckOut', 'concede', 'disconnectForfeit', 'effect'
    )
  );
