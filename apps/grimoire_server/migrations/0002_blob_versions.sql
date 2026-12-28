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
