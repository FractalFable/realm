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
