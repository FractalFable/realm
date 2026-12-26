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
