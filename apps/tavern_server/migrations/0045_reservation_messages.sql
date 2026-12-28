-- How to tell a guest what staff have answered, and how far that has come. Only
-- the message about the latest answer counts, so there is at most one.
ALTER TABLE reservations
  ADD COLUMN email text CHECK (
    email ~ '^[!-~]+@[!-~]+$' AND char_length(email) <= 254
  ),
  -- One of GuestLanguage. The guest's app may know more than the server.
  ADD COLUMN language text CHECK (language ~ '^[a-z]{2}$'),
  -- Tells this message from an earlier one that may still be on its way.
  ADD COLUMN message_id uuid UNIQUE,
  ADD COLUMN message_channel text CHECK (message_channel IN ('email', 'sms')),
  ADD COLUMN message_state text CHECK (
    message_state IN ('waiting', 'sending', 'sent', 'failed')
  ),
  -- When to send it, if it is waiting. If it is sending, when it is clear that the
  -- server stopped in the middle of that.
  ADD COLUMN message_due_at timestamptz,
  ADD COLUMN message_tries integer NOT NULL DEFAULT 0
    CHECK (message_tries >= 0),
  ADD CONSTRAINT reservations_message CHECK (
    (message_id IS NULL) = (message_state IS NULL)
    AND (message_id IS NULL) = (message_channel IS NULL)
    AND coalesce(message_state IN ('waiting', 'sending'), false) = (message_due_at IS NOT NULL)
    AND (message_channel = 'email' AND email IS NULL) IS NOT TRUE
  );
