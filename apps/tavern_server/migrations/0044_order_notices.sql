-- The browsers of guests who want to hear about a takeaway order. A row goes away
-- when the order is over.
CREATE TABLE order_notices (
  order_id uuid PRIMARY KEY REFERENCES orders (id) ON DELETE CASCADE,
  endpoint text NOT NULL CHECK (char_length(endpoint) <= 1024),
  p256dh text NOT NULL CHECK (char_length(p256dh) <= 100),
  auth text NOT NULL CHECK (char_length(auth) <= 100),
  -- The language that the guest has chosen, one of GuestLanguage in tavern_core.
  language text NOT NULL CHECK (char_length(language) <= 10),
  -- What the guest has not been told yet, and since when.
  news text CHECK (news IN ('ready', 'cancelled')),
  news_at timestamptz,
  CHECK ((news IS NULL) = (news_at IS NULL))
);
