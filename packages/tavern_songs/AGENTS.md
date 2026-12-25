# packages/tavern_songs

- **Purpose**: Lets guests of a Tavern venue ask for songs.
- **Allowed deps**: `flutter_bloc`, `material_ui`, `meta`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_songs.dart` (`SongsButton`, `SongsPage`, `SongsCubit`, `SongRepository`, `ApiSongRepository`, `FakeSongRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_songs`.
- **Invariants**: Guests can send a song again after an error, because the server keeps one that waits only once; `normalizeSongText` decides what can be sent, here and on the server; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
