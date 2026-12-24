-- To list the bills that were paid last.
CREATE INDEX bills_closed_at_idx ON bills (closed_at, id)
  WHERE closed_at IS NOT NULL;
