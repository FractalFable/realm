-- Whether players choose the order of the cards that are left after a search.
-- Matches from before have no such choice among their actions, so they keep
-- `false`, or they could not be played again.
ALTER TABLE matches
  ADD COLUMN players_order boolean NOT NULL DEFAULT false;
