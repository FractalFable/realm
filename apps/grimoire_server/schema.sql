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

-- From apps/grimoire_server.

-- One vault per person. Everything here is sealed on their devices: without the
-- passphrase or the recovery key, neither this database nor a backup of it opens
-- a note.
CREATE TABLE vaults (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  -- The device picks it, because every seal below is tied to it.
  vault_id uuid NOT NULL UNIQUE,
  revision integer NOT NULL CHECK (revision >= 0),
  key_version integer NOT NULL CHECK (key_version >= 1),
  cipher_suite text NOT NULL
    CHECK (cipher_suite IN ('xchacha20Poly1305', 'aes256Gcm')),
  -- What Argon2id makes of the passphrase with these opens passphrase_box.
  memory_kib integer NOT NULL CHECK (memory_kib >= 8192),
  iterations integer NOT NULL CHECK (iterations >= 1),
  parallelism integer NOT NULL CHECK (parallelism >= 1),
  salt bytea NOT NULL CHECK (octet_length(salt) BETWEEN 16 AND 64),
  -- The vault's key, sealed twice. 32 bytes and a tag of 16.
  passphrase_nonce bytea NOT NULL CHECK (octet_length(passphrase_nonce) IN (12, 24)),
  passphrase_box bytea NOT NULL CHECK (octet_length(passphrase_box) = 48),
  recovery_nonce bytea NOT NULL CHECK (octet_length(recovery_nonce) IN (12, 24)),
  recovery_box bytea NOT NULL CHECK (octet_length(recovery_box) = 48),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- One row per note. The id is random, and says nothing about the note. A deleted
-- note leaves its row without a nonce and a ciphertext, so that a late save from
-- another device cannot bring it back.
CREATE TABLE vault_blobs (
  vault_id uuid NOT NULL REFERENCES vaults (vault_id) ON DELETE CASCADE,
  blob_id uuid NOT NULL,
  revision integer NOT NULL CHECK (revision >= 0),
  key_version integer NOT NULL CHECK (key_version >= 1),
  cipher_suite text NOT NULL
    CHECK (cipher_suite IN ('xchacha20Poly1305', 'aes256Gcm')),
  nonce bytea CHECK (octet_length(nonce) IN (12, 24)),
  ciphertext bytea
    CHECK (octet_length(ciphertext) BETWEEN 16 AND 1048576),
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (vault_id, blob_id),
  CHECK ((nonce IS NULL) = (ciphertext IS NULL))
);

-- What a note was before, as encrypted as the note itself. Not every save is
-- here: the server keeps one every ten minutes and before each break, and after
-- a day one per day.
-- Deleting a note for good deletes these too.
CREATE TABLE vault_blob_versions (
  vault_id uuid NOT NULL,
  blob_id uuid NOT NULL,
  revision integer NOT NULL CHECK (revision >= 0),
  key_version integer NOT NULL CHECK (key_version >= 1),
  cipher_suite text NOT NULL
    CHECK (cipher_suite IN ('xchacha20Poly1305', 'aes256Gcm')),
  nonce bytea NOT NULL CHECK (octet_length(nonce) IN (12, 24)),
  ciphertext bytea NOT NULL
    CHECK (octet_length(ciphertext) BETWEEN 16 AND 1048576),
  -- When this version was saved, not when the next one replaced it.
  updated_at timestamptz NOT NULL,
  PRIMARY KEY (vault_id, blob_id, revision),
  FOREIGN KEY (vault_id, blob_id)
    REFERENCES vault_blobs (vault_id, blob_id) ON DELETE CASCADE
);
