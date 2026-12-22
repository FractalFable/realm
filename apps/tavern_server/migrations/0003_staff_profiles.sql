-- What Tavern knows about a staff member. Sign-in details are in accounts,
-- which realm_auth owns and creates first.
CREATE TABLE staff_profiles (
  account_id uuid PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
  display_name filled_text NOT NULL CHECK (char_length(display_name) <= 80)
);
