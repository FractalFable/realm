-- A player who takes too long for a turn loses the match.
ALTER TABLE matches
  DROP CONSTRAINT matches_end_reason_check,
  ADD CONSTRAINT matches_end_reason_check CHECK (
    end_reason IN (
      'zeroLifeDamage', 'deckOut', 'concede', 'disconnectForfeit', 'effect',
      'timeLimit'
    )
  );
