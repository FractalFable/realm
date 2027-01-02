-- Whether cards for the top or the bottom of a deck all go to the same end.
-- Matches from before could split them, so they keep `false`, or they could not
-- be played again.
ALTER TABLE matches
  ADD COLUMN one_end boolean NOT NULL DEFAULT false;
