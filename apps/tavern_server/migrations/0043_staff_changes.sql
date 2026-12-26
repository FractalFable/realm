-- What staff changed that no other table remembers, such as on the menu, for the
-- activity log. Rows are only added.
CREATE TABLE staff_changes (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  -- One of ActivityKind in tavern_protocol. A newer server may know more.
  kind filled_text NOT NULL,
  -- ActivityChangeDto in tavern_protocol, with names as they were then.
  details jsonb NOT NULL CHECK (jsonb_typeof(details) = 'object'),
  account_id uuid REFERENCES accounts (id) ON DELETE SET NULL,
  -- Not now(), because changes can wait for each other after they began.
  changed_at timestamptz NOT NULL DEFAULT clock_timestamp()
);

CREATE INDEX staff_changes_account_id_idx ON staff_changes (account_id);
