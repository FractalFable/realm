-- An older server may still run. Whatever it does with both rooms and matches in
-- one transaction begins with this lock (`MatchRepository.lockStarts`), in
-- whichever order it uses them then, so this keeps the two from waiting for each
-- other.
SELECT pg_advisory_xact_lock(hashtext('corsair_match_start'));

-- Whether the players may ask the bot for advice, as the host of the room
-- decided, and who of them did. Everybody at the table sees that.
ALTER TABLE rooms ADD COLUMN allow_coach boolean NOT NULL DEFAULT true;
ALTER TABLE matches
  ADD COLUMN allow_coach boolean NOT NULL DEFAULT true,
  ADD COLUMN p1_coached boolean NOT NULL DEFAULT false,
  ADD COLUMN p2_coached boolean NOT NULL DEFAULT false;
