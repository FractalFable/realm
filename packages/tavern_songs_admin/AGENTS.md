# packages/tavern_songs_admin

- **Purpose**: The songs that guests of a Tavern venue want to hear, for its staff.
- **Allowed deps**: `flutter_bloc`, `intl`, `material_ui`, `realm_client`, `realm_protocol`, `tavern_core`, `tavern_protocol`.
- **Public API**: `lib/tavern_songs_admin.dart` (`SongRequestsScreen`, `SongRequestsCubit`, `SongRequestRepository`, `ApiSongRequestRepository`, `FakeSongRequestRepository`).
- **Commands**: `./scripts/check.sh --quiet packages/tavern_songs_admin`.
- **Invariants**: Every decision about a song can be taken back; if the server cannot be reached, the last list stays and the screen says that it may be out of date; every text exists in English and Slovenian.
- **Tier**: at least Tier 2; run `./scripts/changes.py`.
