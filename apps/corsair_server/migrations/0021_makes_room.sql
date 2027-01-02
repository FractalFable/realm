-- Whether an effect that plays a Character from the trash onto a full board lets
-- the player choose who makes room. Matches from before never asked, so they
-- keep `false`, or they could not be played again.
ALTER TABLE matches
  ADD COLUMN makes_room boolean NOT NULL DEFAULT false;
