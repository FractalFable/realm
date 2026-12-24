-- What the till calls money that guests paid online. Without it, bills with such
-- payments wait for staff.
ALTER TABLE fiscal_settings
  ADD COLUMN online_method_id text
  CHECK (online_method_id ~ '^[!-~]{1,64}$');
