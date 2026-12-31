-- Whether players choose where a Character goes that an effect plays. Matches
-- from before have no such choice among their actions, so they keep `false`, or
-- they could not be played again.
ALTER TABLE matches
  ADD COLUMN players_place boolean NOT NULL DEFAULT false;
