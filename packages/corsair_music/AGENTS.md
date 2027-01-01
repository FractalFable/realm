# packages/corsair_music

- **Purpose**: Background music for Corsair: a player that goes on from page to page, and the player's own songs.
- **Allowed deps**: `corsair_art`, `meta`, `realm_client`, `realm_ui`, `web`.
- **Public API**: `lib/corsair_music.dart`.
- **Commands**: `./scripts/check.sh --quiet packages/corsair_music`.
- **Invariants**: 
  - Never ship a song without a license that allows it. `music/README.md` says for each file who made it, where it is from, and under which license; the dialog names its artist.
  - What the player adds stays on the device: it is never sent anywhere, and no file in their folder is changed or deleted.
  - A song opens late, fails, or ends while another one is chosen: whatever comes from the one before does not count (`MusicPlayer._round`, one audio element or engine per song). Test each new way to change the song for that.
  - A browser is silent until the first touch; `isPlaying` says what the player wants, not what is heard.
  - Without `openMusic` for a system (now everything but browsers, Windows, and macOS), there is no player, and the app shows no control for it.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
