-- The id that every saved API key is bound to, so that a key copied from
-- another venue's database does not open. It never changes.
CREATE TABLE integration_vault (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  venue_id uuid NOT NULL DEFAULT gen_random_uuid()
);

INSERT INTO integration_vault DEFAULT VALUES;

-- The API keys that admins entered, encrypted by realm_vault. The master key is
-- never in the database.
CREATE TABLE integration_credentials (
  provider text PRIMARY KEY CHECK (
    provider IN ('aiLlm', 'payments', 'posFiscal', 'email', 'sms')
  ),
  master_key_version integer NOT NULL CHECK (master_key_version > 0),
  wrapped_key bytea NOT NULL CHECK (octet_length(wrapped_key) = 72),
  -- 40 bytes more than the API key.
  ciphertext bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 41 AND 4136),
  -- The last characters. NULL if the key is too short to show any.
  key_hint text CHECK (key_hint ~ '^\.\.\.[!-~]{4}$'),
  updated_at timestamptz NOT NULL DEFAULT now()
);

-- Who saved or deleted an API key, and when. Rows are only added.
CREATE TABLE integration_credential_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  provider text NOT NULL,
  change text NOT NULL CHECK (change IN ('saved', 'deleted')),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX integration_credential_changes_account_id_idx
  ON integration_credential_changes (account_id);
