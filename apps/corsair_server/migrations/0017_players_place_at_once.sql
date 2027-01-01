-- Whether players choose where a Character goes before the rest of the effect that
-- played it. Matches from before have their answers in the other order, so they
-- keep `false`, or they could not be played again.
ALTER TABLE matches
  ADD COLUMN players_place_at_once boolean NOT NULL DEFAULT false;
