-- The whole schema after all migrations, for reading. A test compares the two,
-- so change this file together with every new migration.

-- From packages/realm_auth.

-- Who can sign in. What an app knows about a person beyond this (such as a
-- display name) goes in the app's own table. Accounts are disabled, not deleted.
CREATE TABLE accounts (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- Printable ASCII in lower case, so that one address is always one account.
  email text NOT NULL UNIQUE
    CHECK (email ~ '^[!-?\[-~]+@[!-?\[-~]+$' AND char_length(email) <= 254),
  role text NOT NULL CHECK (role IN ('admin', 'member')),
  -- NULL until the person opens their link and picks a password.
  password_hash text CHECK (password_hash LIKE '$argon2id$%'),
  created_at timestamptz NOT NULL DEFAULT now(),
  disabled_at timestamptz
);

-- The browser holds the random session id. Here is only its SHA-256 hash, so
-- a leaked backup signs nobody in.
CREATE TABLE sessions (
  id_hash bytea PRIMARY KEY CHECK (octet_length(id_hash) = 32),
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL,
  last_used_at timestamptz NOT NULL,
  expires_at timestamptz NOT NULL CHECK (expires_at > created_at),
  -- Set while an admin has confirmed their password for admin actions.
  elevated_at timestamptz,
  elevated_last_used_at timestamptz,
  CHECK ((elevated_at IS NULL) = (elevated_last_used_at IS NULL))
);

CREATE INDEX sessions_account_id_idx ON sessions (account_id);

-- Browsers that an account signed in from before. This signs nobody in. It
-- only keeps strangers' failed attempts from locking out the real person.
-- A shared tablet has one row for everyone who uses it.
CREATE TABLE known_devices (
  token_hash bytea NOT NULL CHECK (octet_length(token_hash) = 32),
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  PRIMARY KEY (token_hash, account_id)
);

CREATE INDEX known_devices_account_id_idx ON known_devices (account_id);

-- Links that work once. Using one deletes its row.
CREATE TABLE one_time_tokens (
  token_hash bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
  purpose text NOT NULL CHECK (purpose IN ('setup', 'invite')),
  -- UNIQUE: a new invite has to replace the previous one.
  account_id uuid UNIQUE REFERENCES accounts (id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL,
  -- The setup link creates its account. An invite belongs to one.
  CHECK ((purpose = 'invite') = (account_id IS NOT NULL))
);

CREATE UNIQUE INDEX one_time_tokens_setup_idx ON one_time_tokens (purpose)
  WHERE purpose = 'setup';

-- At most one row. Without it, the defaults here apply.
CREATE TABLE auth_settings (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  idle_minutes integer NOT NULL DEFAULT 30 CHECK (idle_minutes BETWEEN 5 AND 120)
);

-- From this server.

-- Player profiles and ratings, stored separately from realm_auth accounts.
CREATE TABLE player_profiles (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  handle text NOT NULL CHECK (char_length(handle) BETWEEN 3 AND 24),
  avatar_seed integer NOT NULL DEFAULT 1,
  mmr_casual integer NOT NULL DEFAULT 1000,
  mmr_ranked integer NOT NULL DEFAULT 1000,
  wins integer NOT NULL DEFAULT 0 CHECK (wins >= 0),
  losses integer NOT NULL DEFAULT 0 CHECK (losses >= 0),
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX player_profiles_lower_handle_idx
  ON player_profiles (lower(handle));

-- The same handle, whatever its capital letters and however a device writes them.
CREATE UNIQUE INDEX player_profiles_handle_key_idx ON player_profiles ((
  normalize(lower(normalize(handle, NFKC) COLLATE "und-x-icu"), NFC) COLLATE "C"
));

-- Cloud-persisted player decks with server-computed legality flags.
CREATE TABLE decks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 80),
  leader_card_id text NOT NULL,
  main_deck_jsonb jsonb NOT NULL,
  is_valid boolean NOT NULL,
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX decks_owner_updated_idx
  ON decks (owner_account_id, updated_at DESC);

-- Multiplayer rooms and Casual/Ranked matchmaking queue.
CREATE TABLE rooms (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  code text NOT NULL UNIQUE,
  title text NOT NULL CHECK (char_length(trim(title)) BETWEEN 1 AND 80),
  visibility text NOT NULL CHECK (visibility IN ('publicRoom', 'privateRoom')),
  status text NOT NULL CHECK (status IN ('waiting', 'active', 'finished')),
  host_account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  host_deck_jsonb jsonb NOT NULL,
  guest_account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  allow_spectators boolean NOT NULL DEFAULT true,
  match_id uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  -- Whether the players may ask the bot for advice.
  allow_coach boolean NOT NULL DEFAULT true,
  -- The format that both decks have to fit, or NULL for every deck.
  format_id text CHECK (char_length(format_id) BETWEEN 1 AND 120)
);

CREATE INDEX rooms_status_visibility_idx
  ON rooms (status, visibility, created_at DESC);

CREATE TABLE matchmaking_queue (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  mode text NOT NULL CHECK (mode IN ('casual', 'ranked')),
  deck_jsonb jsonb NOT NULL,
  mmr integer NOT NULL,
  enqueued_at timestamptz NOT NULL DEFAULT now(),
  matched_match_id uuid
);

CREATE INDEX matchmaking_queue_mode_enqueued_idx
  ON matchmaking_queue (mode, enqueued_at ASC)
  WHERE matched_match_id IS NULL;

CREATE TABLE tournaments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name text NOT NULL CHECK (char_length(trim(name)) BETWEEN 1 AND 60),
  status text NOT NULL CHECK (
    status IN ('signUp', 'running', 'finished', 'cancelled')
  ),
  host_account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  -- How many play the bracket, as the host chose, or NULL for the usual number.
  bracket_size integer CHECK (bracket_size IN (0, 2, 4, 8, 16)),
  -- Its rounds and results, from the start on.
  tournament_jsonb jsonb,
  -- The highest number that a player has had. Nobody else gets it again.
  last_number integer NOT NULL DEFAULT 0,
  created_at timestamptz NOT NULL DEFAULT now(),
  changed_at timestamptz NOT NULL DEFAULT now(),
  -- The format that the decks have to fit when it starts, or NULL for every one.
  format_id text CHECK (char_length(format_id) BETWEEN 1 AND 120),
  CHECK (status NOT IN ('running', 'finished') OR tournament_jsonb IS NOT NULL),
  CHECK (status <> 'signUp' OR tournament_jsonb IS NULL)
);

CREATE INDEX tournaments_status_idx ON tournaments (status, changed_at DESC);
CREATE INDEX tournaments_host_idx ON tournaments (host_account_id);

-- Who has signed up, and with which deck. `number` stands for them in
-- `tournament_jsonb`.
CREATE TABLE tournament_players (
  tournament_id uuid NOT NULL REFERENCES tournaments (id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  number integer NOT NULL CHECK (number >= 1),
  deck_jsonb jsonb NOT NULL,
  PRIMARY KEY (tournament_id, account_id),
  UNIQUE (tournament_id, number)
);

CREATE INDEX tournament_players_account_idx ON tournament_players (account_id);

-- Authoritative match records and deterministic action logs for replays.
CREATE TABLE matches (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  mode text NOT NULL CHECK (
    mode IN ('room', 'casual', 'ranked', 'arena', 'tournament')
  ),
  p1_account_id uuid NOT NULL REFERENCES accounts (id),
  p2_account_id uuid NOT NULL REFERENCES accounts (id),
  seed integer NOT NULL,
  pack_version text NOT NULL,
  p1_deck_jsonb jsonb NOT NULL,
  p2_deck_jsonb jsonb NOT NULL,
  allow_spectators boolean NOT NULL DEFAULT true,
  status text NOT NULL CHECK (status IN ('active', 'finished')),
  winner_seat text CHECK (winner_seat IN ('p1', 'p2')),
  end_reason text CHECK (
    end_reason IN (
      'zeroLifeDamage', 'deckOut', 'concede', 'disconnectForfeit', 'effect',
      'timeLimit', 'roundTime'
    )
  ),
  started_at timestamptz NOT NULL DEFAULT now(),
  ended_at timestamptz,
  -- Whether the players may ask the bot for advice.
  allow_coach boolean NOT NULL DEFAULT true,
  -- Who asked it. Everybody at the table sees that.
  p1_coached boolean NOT NULL DEFAULT false,
  p2_coached boolean NOT NULL DEFAULT false,
  -- Whether players choose a target themselves even if only one fits.
  players_choose boolean NOT NULL DEFAULT false,
  -- Whether they choose where a Character goes that an effect plays.
  players_place boolean NOT NULL DEFAULT false,
  -- When the time for a game of a tournament is over, and the turn after which
  -- it ends, once that is so.
  ends_at timestamptz,
  last_turn integer,
  tournament_id uuid REFERENCES tournaments (id) ON DELETE SET NULL,
  -- Whether players choose that place before the rest of that effect.
  players_place_at_once boolean NOT NULL DEFAULT false,
  -- Whether players order the cards that are left after a search.
  players_order boolean NOT NULL DEFAULT false,
  -- Whether cards for the top or the bottom of a deck all go to the same end.
  one_end boolean NOT NULL DEFAULT false,
  -- Whether an effect that plays a Character from the trash onto a full board
  -- lets the player choose who makes room.
  makes_room boolean NOT NULL DEFAULT false
);

CREATE INDEX matches_started_idx ON matches (started_at DESC);
CREATE INDEX matches_p1_idx ON matches (p1_account_id);
CREATE INDEX matches_p2_idx ON matches (p2_account_id);
CREATE INDEX matches_ends_at_idx ON matches (ends_at)
  WHERE status = 'active' AND ends_at IS NOT NULL;
CREATE INDEX matches_tournament_idx ON matches (tournament_id)
  WHERE tournament_id IS NOT NULL;

CREATE TABLE match_actions (
  match_id uuid NOT NULL REFERENCES matches (id) ON DELETE CASCADE,
  seq integer NOT NULL CHECK (seq >= 1),
  actor_seat text NOT NULL CHECK (actor_seat IN ('p1', 'p2')),
  action_jsonb jsonb NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (match_id, seq)
);

-- Invites for new players while registration is invite-only. Using one deletes
-- its row. Only the hash of its code is kept, so a leaked backup lets nobody in.
CREATE TABLE player_invites (
  code_hash bytea PRIMARY KEY CHECK (octet_length(code_hash) = 32),
  created_at timestamptz NOT NULL DEFAULT now(),
  expires_at timestamptz NOT NULL
);

-- How many copies of each card a player owns, wants, and plans to buy. The card
-- can be from a pack that only the player has, so it refers to no other table.
CREATE TABLE card_lists (
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  card_id text NOT NULL CHECK (char_length(card_id) BETWEEN 1 AND 64),
  owned integer NOT NULL CHECK (owned BETWEEN 0 AND 999),
  wanted integer NOT NULL CHECK (wanted BETWEEN 0 AND 999),
  to_buy integer NOT NULL CHECK (to_buy BETWEEN 0 AND 999),
  PRIMARY KEY (account_id, card_id),
  CHECK (owned + wanted + to_buy > 0)
);

-- Which changes of the card lists were made, so that one whose answer got lost
-- can be sent again without counting twice.
CREATE TABLE card_list_requests (
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  request_id text NOT NULL CHECK (request_id ~ '^[0-9a-f]{32}$'),
  made_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, request_id)
);

-- The moments that players marked in their matches, to find them in the replay.
-- `seq` is the last action before the moment, or 0 before the first one. Only
-- the player who set a checkpoint gets to see it.
CREATE TABLE match_checkpoints (
  match_id uuid NOT NULL REFERENCES matches (id) ON DELETE CASCADE,
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  seq integer NOT NULL CHECK (seq >= 0),
  set_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (match_id, account_id, seq)
);

CREATE INDEX match_checkpoints_account_idx ON match_checkpoints (account_id);

-- The latest run of each player in the online arena.
CREATE TABLE arena_runs (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  run_id uuid NOT NULL DEFAULT gen_random_uuid(),
  -- With the seed that decides what is on offer, which no player may learn.
  run_jsonb jsonb NOT NULL,
  best_wins integer CHECK (best_wins >= 0),
  -- While the player looks for an opponent: since when, and when their app last
  -- asked. Whoever has closed it is not matched.
  waiting_since timestamptz,
  asked_at timestamptz,
  -- The match whose result does not count in the run yet.
  match_id uuid,
  CHECK ((waiting_since IS NULL) = (asked_at IS NULL)),
  CHECK (waiting_since IS NULL OR match_id IS NULL)
);

CREATE INDEX arena_runs_waiting_idx ON arena_runs (waiting_since)
  WHERE waiting_since IS NOT NULL;

-- What an account keeps for the devices of its player, such as their voyage.
-- The app decides what is in it; the server only hands it on. `revision` counts
-- all changes of an account, so a device sees what is new to it. One that is gone
-- keeps its row without data for a while, so that no revision comes twice.
CREATE TABLE account_saves (
  account_id uuid NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
  name text NOT NULL CHECK (char_length(name) BETWEEN 1 AND 120),
  revision bigint NOT NULL CHECK (revision > 0),
  format integer NOT NULL CHECK (format > 0),
  data text,
  saved_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (account_id, name),
  UNIQUE (account_id, revision)
);
