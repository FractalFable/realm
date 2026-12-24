-- The key that this server signs its notifications with, encrypted by
-- realm_vault. The server makes it by itself. At most one row.
CREATE TABLE push_sender_key (
  only_row boolean PRIMARY KEY DEFAULT true CHECK (only_row),
  master_key_version integer NOT NULL CHECK (master_key_version > 0),
  wrapped_key bytea NOT NULL CHECK (octet_length(wrapped_key) = 72),
  ciphertext bytea NOT NULL CHECK (octet_length(ciphertext) BETWEEN 41 AND 4136)
);

-- The browsers that get notifications. Each belongs to a session and goes away
-- with it: when the person signs out, and when an admin locks them out.
CREATE TABLE push_subscriptions (
  session_id_hash bytea PRIMARY KEY
    REFERENCES sessions (id_hash) ON DELETE CASCADE,
  endpoint text NOT NULL UNIQUE CHECK (char_length(endpoint) <= 1024),
  p256dh text NOT NULL CHECK (char_length(p256dh) <= 100),
  auth text NOT NULL CHECK (char_length(auth) <= 100)
);
