-- The format that decks have to fit, by its ID in the card pack, such as
-- `standard`. NULL allows every deck, which is what rooms and tournaments from
-- before keep.
--
-- An older server may still run. Whatever it does with matches and other tables
-- in one transaction begins with this lock (`MatchRepository.lockStarts`), so
-- this keeps the two from waiting for each other.
SELECT pg_advisory_xact_lock(hashtext('corsair_match_start'));

ALTER TABLE rooms
  ADD COLUMN format_id text CHECK (char_length(format_id) BETWEEN 1 AND 120);
ALTER TABLE tournaments
  ADD COLUMN format_id text CHECK (char_length(format_id) BETWEEN 1 AND 120);
