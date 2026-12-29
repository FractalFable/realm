-- Handles can have letters of any language. Two are the same if they differ only
-- in capital letters, or in how a device writes the same letter: "š" as one
-- character or as two. The older index can't tell for all of them: what lower()
-- does there depends on the locale of the database.
CREATE UNIQUE INDEX player_profiles_handle_key_idx ON player_profiles ((
  normalize(lower(normalize(handle, NFKC) COLLATE "und-x-icu"), NFC) COLLATE "C"
));
