-- An older server may still run, and it uses rooms before matches. This keeps
-- the two of them from waiting for each other.
LOCK TABLE rooms IN ACCESS EXCLUSIVE MODE;

-- Whether the players may ask the bot for advice, as the host of the room
-- decided.
ALTER TABLE rooms ADD COLUMN allow_coach boolean NOT NULL DEFAULT true;
ALTER TABLE matches ADD COLUMN allow_coach boolean NOT NULL DEFAULT true;
