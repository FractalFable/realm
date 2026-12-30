-- Whether players choose the target of an effect themselves even if only one
-- fits. Matches from before have no such choice among their actions, so they
-- keep `false`, or they could not be played again.
ALTER TABLE matches
  ADD COLUMN players_choose boolean NOT NULL DEFAULT false;
