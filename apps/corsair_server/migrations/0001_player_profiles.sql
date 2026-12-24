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
